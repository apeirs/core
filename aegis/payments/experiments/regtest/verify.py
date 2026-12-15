"""Byte-oriented, offline payment checks. No transport, signer or wallet access."""
from policy import Decision, MAX_MONEY, check_outputs, check_totals, require
from bitcoin.core import CTransaction, Hash160
from bitcoin.core.script import CScript, SignatureHash, SIGVERSION_WITNESS_V0, SIGHASH_ALL
from bitcoin.core.script import OP_DUP, OP_HASH160, OP_EQUALVERIFY, OP_CHECKSIG
from cryptography.hazmat.primitives.asymmetric import ec, utils
from cryptography.hazmat.primitives import hashes
from cryptography.exceptions import InvalidSignature
from embit.bip32 import HDKey, HDError
from embit.networks import NETWORKS
from embit.descriptor.checksum import add_checksum

BASE = [0x80000054, 0x80000001, 0x80000000]
NETWORK = 'regtest'


def descriptors(account):
    return [add_checksum(f'wpkh({account}/{branch}/*)') for branch in (0, 1)]


def derive(key, path):
    require(len(path) == len(BASE)+2 and path[:3] == BASE and
            all(type(i) is int for i in path) and path[3] in (0, 1) and
            0 <= path[4] < 2**31, 'account path')
    return bytes(CScript([0, Hash160(key.derive(path[3:]).sec())]))


def parse(raw):
    require(type(raw) is bytes and 0 < len(raw) <= 100_000, 'transaction size')
    try:
        tx = CTransaction.deserialize(raw)
    except Exception as exc:
        raise ValueError('malformed transaction') from exc
    require(tx.serialize() == raw, 'noncanonical transaction')
    return tx


def coin_for(vin, previous):
    prev = parse(previous[vin.prevout.hash])
    require(prev.GetTxid() == vin.prevout.hash, 'previous transaction hash')
    require(vin.prevout.n < len(prev.vout) and not vin.scriptSig, 'prevout or scriptSig')
    coin = prev.vout[vin.prevout.n]
    require(0 < coin.nValue <= MAX_MONEY, 'funding amount')
    return coin


def pre_sign(instruction, descriptor, previous, unsigned):
    """Only match returns bytes. The caller supplies the authenticated records."""
    if not instruction or not descriptor or previous is None:
        return Decision('hold', 'missing instruction, descriptor or funding evidence')
    try:
        return _assess(instruction, descriptor, previous, unsigned)
    except KeyError:
        return Decision('hold', 'missing instruction field or funding evidence')
    except (TypeError, ValueError, IndexError, OverflowError, AttributeError, HDError) as exc:
        return Decision('reject', str(exc))


def _assess(intent, descriptor, previous, unsigned):
    require(intent['network'] == NETWORK, 'network')
    account = intent['account']
    require(descriptor == descriptors(account), 'account descriptor')
    try:
        key = HDKey.from_base58(account)
    except Exception as exc:
        raise ValueError('account encoding') from exc
    require(not key.is_private and key.version == NETWORKS[NETWORK]['xpub']
            and key.depth == len(BASE) and key.child_number == BASE[-1], 'account origin')
    tx = parse(unsigned)
    require(tx.serialize(dict(include_witness=False)) == unsigned, 'witness in proposal')
    require(tx.nVersion == 2, 'version')
    require(tx.nLockTime == 0, 'locktime')
    require(1 <= len(tx.vin) == len(intent['inputs']) <= 3 and len(tx.vout) == 2, 'shape')
    require(len(set(v.prevout for v in tx.vin)) == len(tx.vin), 'duplicate input')
    for field in ('amount', 'fee_cap', 'debit_cap'):
        value = intent[field]
        require(type(value) is int and 0 <= value <= MAX_MONEY, field)
    pay = bytes.fromhex(intent['recipient_script'])
    change = derive(key, BASE + [1, intent['change_index']])
    require(len(pay) == 22 and pay == CScript([0, pay[2:]]) and pay != change, 'recipient script')
    retained = check_outputs(intent, [(o.scriptPubKey, o.nValue) for o in tx.vout], pay, change)
    total = 0
    missing = False
    for vin, item in zip(tx.vin, intent['inputs']):
        require(vin.nSequence == 0xffffffff, 'sequence')
        require(not vin.scriptSig, 'scriptSig')
        require(type(item['vout']) is int and vin.prevout.n == item['vout'] and
                vin.prevout.hash[::-1].hex() == item['txid'], 'outpoint')
        script = derive(key, item['path'])
        require(script != change, 'reused input as change')
        if vin.prevout.hash not in previous:
            missing = True
            continue
        coin = coin_for(vin, previous)
        require(coin.scriptPubKey == script, 'input ownership')
        total += coin.nValue
    if missing:
        return Decision('hold', 'missing previous transaction')
    fee, debit = check_totals(intent, total, retained)
    return Decision('match', 'policy satisfied', unsigned, fee, debit)


def post_sign(approved, previous, signed):
    """Pass only the immutable bytes returned by a matching pre_sign decision."""
    tx = parse(signed)
    require(tx.serialize(dict(include_witness=False)) == approved, 'approval mismatch')
    require(len(tx.vin) == len(tx.wit.vtxinwit) > 0, 'witness count')
    require(len(set(i.prevout for i in tx.vin)) == len(tx.vin), 'duplicate input')
    for j, vin in enumerate(tx.vin):
        require(vin.prevout.hash in previous, 'missing funding')
        coin = coin_for(vin, previous)
        sig, key = tx.wit.vtxinwit[j].scriptWitness.stack
        require(len(key) == 33 and coin.scriptPubKey == CScript([0, Hash160(key)]), 'funding script')
        require(sig and sig[-1] == SIGHASH_ALL, 'signature scope')
        code = CScript([OP_DUP, OP_HASH160, Hash160(key), OP_EQUALVERIFY, OP_CHECKSIG])
        digest = SignatureHash(code,tx,j,SIGHASH_ALL,amount=coin.nValue,
                               sigversion=SIGVERSION_WITNESS_V0)
        pk = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256K1(),key)
        try:
            pk.verify(sig[:-1],digest,ec.ECDSA(utils.Prehashed(hashes.SHA256())))
        except InvalidSignature as e:
            raise ValueError(f'invalid signature {j}') from e
    return tx
