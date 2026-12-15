"""Disposable local integration test. No wallet, chain or recipient arguments."""
import json
import os
import secrets
import subprocess
import tempfile
from pathlib import Path
from decimal import Decimal
from bitcoin.core import CTransaction, CTxIn, CTxOut, COutPoint
from bitcoin.core.script import CScript
from trezorlib import btc, debuglink, messages as m
from trezorlib._internal.emulator import CoreEmulator
from mnemonic import Mnemonic
from bech32 import encode, decode
from verify import check, require
from guard import Guard, authorize

PIN = 'abe661791ad467b534c645e2d0508ee0b83c22012ce286cfdfb3005b8113e27a'
BASE = [0x80000054, 0x80000001, 0x80000000]
WIT = m.InputScriptType.SPENDWITNESS


def spk(address):
    v, h = decode('bcrt', address)
    require(v == 0 and len(h) == 20, 'expected regtest witness address')
    return CScript(bytes([0,20])+bytes(h))


def trial(rpc, client, session):
    # Synthetic external instruction fixed before composition.
    recipient = encode('bcrt', 0, bytes(range(1,21)))
    account = btc.get_public_node(session, BASE, coin_name='Regtest',
                                  script_type=WIT, ignore_xpub_magic=True).xpub

    def derive(branch, index):
        desc = rpc('getdescriptorinfo', f'wpkh({account}/{branch}/{index})')['descriptor']
        address, = rpc('deriveaddresses', desc)
        require(address == btc.get_address(session, 'Regtest', BASE+[branch,index],
                                           script_type=WIT), 'derivation disagreement')
        return address

    rpc('createwallet','miner')
    miner = rpc('getnewaddress', '', 'bech32')
    rpc('generatetoaddress', 103, miner)
    coins = rpc('listunspent', 100)[:2]
    require(len(coins) == 2 and all(c['amount'] == 50 for c in coins), 'mining setup')
    destinations = [derive(1,0), derive(0,0), derive(0,1)]
    raw = rpc('createrawtransaction', [{'txid':c['txid'],'vout':c['vout']} for c in coins],
              [{destinations[0]:'99.99799000'},{destinations[1]:'0.00120000'},
               {destinations[2]:'0.00080000'}])
    funding = rpc('signrawtransactionwithwallet', raw)
    require(funding['complete'], 'funding')
    prevhex = funding['hex']
    tid = rpc('sendrawtransaction', prevhex)
    block, = rpc('generatetoaddress', 1, miner)
    prev = CTransaction.deserialize(bytes.fromhex(prevhex))
    require(prev.GetTxid()[::-1].hex() == tid, 'funding id')
    # The account is fresh. This is its entire prior history.
    used = {o.scriptPubKey for o in prev.vout}
    index = next(i for i in range(10) if spk(derive(1,i)) not in used)
    change = derive(1,index)
    inputs, vin = [], []
    for j, addr in enumerate(destinations[1:]):
        n, = [n for n,out in enumerate(prev.vout) if out.scriptPubKey == spk(addr)]
        coin = rpc('gettxout', tid, n)
        amount = prev.vout[n].nValue
        require(coin['confirmations'] >= 1 and coin['value']*10**8 == amount and
                coin['scriptPubKey']['hex'] == spk(addr).hex(), 'unconfirmed or wrong funding')
        vin.append(CTxIn(COutPoint(prev.GetTxid(),n)))
        inputs.append(m.TxInputType(address_n=BASE+[0,j],prev_hash=bytes.fromhex(tid),
                      prev_index=n,amount=amount,sequence=0xffffffff,script_type=WIT))
    require(sum(i.amount for i in inputs) == 200000, 'unexpected input total')
    # Capture funding authority and account-derived scripts before composition.
    require(index == 1, 'unexpected change index')
    owned = tuple(bytes(spk(a)) for a in destinations)
    retained = bytes(spk(change))
    epoch = secrets.randbits(128)+1
    pay = m.TxOutputType(amount=50000, address=recipient)
    back = m.TxOutputType(amount=149000, address_n=BASE+[1,index],
                          script_type=m.OutputScriptType.PAYTOWITNESS)
    outputs = [(pay, recipient),(back, change)]
    secrets.SystemRandom().shuffle(outputs)
    proposal = CTransaction(vin, [CTxOut(o.amount,spk(a)) for o,a in outputs], nVersion=2)
    approved = proposal.serialize()
    permit = authorize(epoch, approved, bytes.fromhex(prevhex), bytes.fromhex(tid),
                       owned, retained)
    lookup = {bytes.fromhex(tid): btc.from_json(rpc('decoderawtransaction', prevhex))}
    tr = client.transport
    write, read = tr.write_chunk, tr.read_chunk
    packets = []

    def forward(data):
        packets.append(('host', bytes(data).hex()))
        return write(data)

    guard = Guard(permit, forward)

    def send(data):
        guard.packet(epoch, True, data)

    def receive(*args, **kw):
        data = read(*args, **kw)
        guard.packet(epoch, False, data)
        packets.append(('device', bytes(data).hex()))
        return data

    tr.write_chunk, tr.read_chunk = send, receive
    try:
        _, signed = btc.sign_tx(session,'Regtest',inputs,[o for o,_ in outputs],
                                prev_txes=lookup,version=2,serialize=True)
        require(guard.finished, 'missing finish')
    finally:
        guard.abort()
        tr.write_chunk, tr.read_chunk = write, read
    record = dict(account=account, funding=prevhex, funding_block=block, change_index=index,
                  approved=approved.hex(), packets=packets, signed=signed.hex())
    tx = check(record)
    result, = rpc('testmempoolaccept',[signed.hex()])
    require(result['allowed'], 'mempool rejection')
    txid = rpc('sendrawtransaction',signed.hex())
    mined, = rpc('generatetoaddress',1,miner)
    confirmed = rpc('getrawtransaction',txid,1,mined)
    require(confirmed['confirmations'] == 1 and confirmed['hex'] == signed.hex() and
            tx.GetTxid()[::-1].hex() == txid, 'confirmation mismatch')
    record.update(txid=txid, wtxid=confirmed['hash'], block=mined, confirmations=1,
                  proof=rpc('gettxoutproof',[txid],mined))
    require(rpc('verifytxoutproof',record['proof']) == [txid], 'inclusion')
    return record


def main(root):
    import hashlib
    exe = Path(os.environ['EMULATOR']).resolve()
    require(hashlib.sha256(exe.read_bytes()).hexdigest() == PIN, 'emulator digest')
    wrapper = root/'start'
    wrapper.write_text('#!/bin/sh\nexec /lib64/ld-linux-x86-64.so.2 "$EMU" "$@"\n')
    wrapper.chmod(0o700)
    os.environ['EMU'] = str(exe)
    em = CoreEmulator(wrapper, str(root), headless=True, port=23941, logfile=os.devnull)
    options = ['-regtest',f'-datadir={root}','-rpcport=28443']

    def rpc(method, *args):
        cmd = ['bitcoin-cli',*options,'-rpcwait','-rpcwaittimeout=15',method]
        response = subprocess.check_output(cmd+[a if isinstance(a,str) else json.dumps(a)
                                                for a in args],text=True).strip()
        try:
            return json.loads(response,parse_float=Decimal)
        except json.JSONDecodeError:
            return response

    node = subprocess.Popen(['bitcoind',*options,'-networkactive=0','-listen=0','-connect=0',
                             '-dnsseed=0','-printtoconsole=0'])
    try:
        require(rpc('getblockchaininfo')['chain'] == 'regtest' and
                rpc('getnetworkinfo')['version'] == 290000 and
                not rpc('getnetworkinfo')['networkactive'], 'isolated Core 29.0 required')
        em.start()
        c = em.client
        f = c.features
        require((f.major_version,f.minor_version,f.patch_version)==(2,10,0)
                and not f.initialized, 'expected fresh emulator')
        debuglink.load_device(c.get_seedless_session(), Mnemonic('english').generate(128),
                              None, False, 'Regtest only')
        return trial(rpc,c,c.get_session())
    finally:
        node.terminate()
        node.wait(timeout=30)
        em.stop()


if __name__ == '__main__':
    with tempfile.TemporaryDirectory() as d:
        result = main(Path(d))
    with open('capture.json','x') as f:
        json.dump(result,f,indent=2)
        f.write('\n')
    print('Confirmed on isolated regtest',result['block'])
