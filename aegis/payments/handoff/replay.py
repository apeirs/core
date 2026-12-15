"""Cross-check the proposed Lean encoder with the public #233 observation."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from bitcoin.core import CTransaction

raw = Path(sys.argv[1]).read_bytes()
change_first = hashlib.sha256(raw).hexdigest() == '2caf3f698a8cf8f6f955ab3ba0911514e1e3e74750397227fed0488176627b88'
if not change_first and hashlib.sha256(raw).hexdigest() != 'f9870e01b3b4fb8bdba289b3f35953c2bffb74f0ed99349d6f0c23929279b80a':
    raise ValueError('use the pinned fixture')
case = json.loads(raw)
old = CTransaction.deserialize(bytes.fromhex(case['funding']))
groups = []
for side, data in case['packets']:
    if side == 'host':
        if not groups or last != side:
            groups.append([])
        groups[-1].extend(bytes.fromhex(data))
    last = side
src = Path(__file__).with_name('HandoffSpec.lean').read_text()
src += f'''
open Aegis.Handoff
def sample : Approval := {{
  epoch := 1
  txid := {list(old.GetTxid()[::-1])}
  priorHash := fun i => ({[list(v.prevout.hash[::-1]) for v in old.vin]} : List Message)[i.val]!
  priorIndex := fun i => ({[v.prevout.n for v in old.vin]} : List Nat)[i.val]!
  priorScript := fun i => ({[list(bytes(v.scriptPubKey)) for v in old.vout]} : List Message)[i.val]!
  changeFirst := {str(change_first).lower()}
}}
def main : IO Unit := do
  IO.println (repr (sample.start :: (schedule sample).filterMap sample.answer))
'''
with tempfile.TemporaryDirectory() as d:
    path = Path(d)/'Sample.lean'
    path.write_text(src)
    run = subprocess.run(['lean','--run',str(path)], stdout=subprocess.PIPE)
    if run.returncode:
        raise RuntimeError(run.stdout.decode())
    result = json.loads(run.stdout)
if len(groups) != 28 or result != groups:
    raise ValueError(f'difference at {[i for i,(a,b) in enumerate(zip(result,groups)) if a!=b]}')
print('28 host messages match, including framing and padding')
