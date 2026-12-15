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
from adapter import check
from verify import BASE, descriptors, pre_sign, post_sign, require

PIN = 'abe661791ad467b534c645e2d0508ee0b83c22012ce286cfdfb3005b8113e27a'
# (branch, child, satoshis) for each spendable funding output.
CASES = {
    'one': [(0, 12, 90000)],
    'two': [(0, 0, 120000), (0, 1, 80000)],
    'three': [(0, 7, 120000), (1, 0, 30000), (0, 3, 80000)],
}
WIT = m.InputScriptType.SPENDWITNESS


def spk(address):
    v, h = decode('bcrt', address)
    require(v == 0 and len(h) == 20, 'expected regtest witness address')
    return CScript(bytes([0,20])+bytes(h))


def trial(rpc, client, session, case):
    # Synthetic external instruction fixed before composition.
    plan = CASES[case]
    recipient = encode('bcrt', 0, bytes(range(1,21)))
    intent = dict(network='regtest', recipient_script=spk(recipient).hex(),
                  amount=50000, fee_cap=1000, debit_cap=51000)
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
    destinations = [derive(b,i) for b,i,_ in plan]
    # The third case spends a previous output on the internal branch.
    reserve = miner if case == 'three' else derive(1,0)
    amounts = [n for _,_,n in plan]
    def btc_value(n):
        return format(Decimal(n)/10**8, '.8f')
    outputs = [{reserve:btc_value(100*10**8-sum(amounts)-1000)}]
    outputs.extend({a:btc_value(n)} for a,n in zip(destinations,amounts))
    raw = rpc('createrawtransaction', [{'txid':c['txid'],'vout':c['vout']} for c in coins],
              outputs)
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
    facts = []
    for (branch, child, expected), addr in zip(plan, destinations):
        path = BASE+[branch,child]
        n, = [n for n,out in enumerate(prev.vout) if out.scriptPubKey == spk(addr)]
        coin = rpc('gettxout', tid, n)
        amount = prev.vout[n].nValue
        require(coin['confirmations'] >= 1 and coin['value']*10**8 == amount and
                coin['scriptPubKey']['hex'] == spk(addr).hex(), 'unconfirmed or wrong funding')
        require(amount == expected,'unexpected funding amount')
        facts.append(dict(txid=tid, vout=n, path=path))
        vin.append(CTxIn(COutPoint(prev.GetTxid(),n)))
        inputs.append(m.TxInputType(address_n=path,prev_hash=bytes.fromhex(tid),
                      prev_index=n,amount=amount,sequence=0xffffffff,script_type=WIT))
    intent.update(account=account, inputs=facts, change_index=index)
    descriptor = descriptors(account)
    for desc in descriptor:
        require(rpc('getdescriptorinfo',desc)['descriptor'] == desc, 'descriptor disagreement')
    pay = m.TxOutputType(amount=intent['amount'], address=recipient)
    back = m.TxOutputType(amount=sum(amounts)-pay.amount-1000, address_n=BASE+[1,index],
                          script_type=m.OutputScriptType.PAYTOWITNESS)
    outputs = [(pay, recipient),(back, change)]
    secrets.SystemRandom().shuffle(outputs)
    proposal = CTransaction(vin, [CTxOut(o.amount,spk(a)) for o,a in outputs], nVersion=2)
    evidence = {prev.GetTxid(): bytes.fromhex(prevhex)}
    decision = pre_sign(intent, descriptor, evidence, proposal.serialize())
    approved = decision.before_sign(proposal.serialize())
    lookup = {bytes.fromhex(tid): btc.from_json(rpc('decoderawtransaction', prevhex))}
    tr = client.transport
    write, read = tr.write_chunk, tr.read_chunk
    packets = []

    def send(data, **kw):
        packets.append(('host', bytes(data).hex()))
        return write(data, **kw)

    def receive(*args, **kw):
        data = read(*args, **kw)
        packets.append(('device', bytes(data).hex()))
        return data

    tr.write_chunk, tr.read_chunk = send, receive
    try:
        _, signed = btc.sign_tx(session,'Regtest',inputs,[o for o,_ in outputs],
                                prev_txes=lookup,version=2,serialize=True)
    finally:
        tr.write_chunk, tr.read_chunk = write, read
    # Check the originally approved bytes before consulting the session recording.
    tx = post_sign(approved, evidence, signed)
    record = dict(instruction=intent, descriptor=descriptor, account=account, funding=prevhex, funding_block=block, change_index=index,
                  approved=approved.hex(), packets=packets, signed=signed.hex())
    check(record)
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


def main(root, case):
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
        return trial(rpc,c,c.get_session(),case)
    finally:
        node.terminate()
        node.wait(timeout=30)
        em.stop()


if __name__ == '__main__':
    for case in CASES:
        with tempfile.TemporaryDirectory() as d:
            result = main(Path(d), case)
        with open(case+'.json','x') as f:
            json.dump(result,f,indent=2)
            f.write('\n')
        print(case, 'confirmed on isolated regtest',result['block'])
