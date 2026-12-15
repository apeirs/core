-- Candidate statements only. Do not edit these definitions in a proof change.
-- The independently reviewed Bitcoin interpretation supplies Facts, never the wallet.
namespace Aegis.Payment

abbrev Bytes := List UInt8
abbrev Point := Bytes × Nat

structure Output where
  script : Bytes
  sats : Nat
  deriving DecidableEq

structure Instruction where
  network : Bytes
  recipient : Output
  allowed : List Point
  feeCap : Nat
  debitCap : Nat

-- An independent, canonical decode of the entire unsigned byte string.
structure Facts where
  raw : Bytes
  network : Bytes
  refs : List Point
  outputs : List Output
  version : Nat
  locktime : Nat
  sequences : List Nat
  emptyScripts : Bool

-- Verified previous transaction hash, selected output, owner and spendability
-- are required before supplying some amount. Unverified facts map to none.
structure Evidence where
  coin : Point → Option Nat
  changeScript : Option Bytes
  authenticated : Bool
  fresh : Bool

inductive Status where
  | hold | reject | matched
  deriving DecidableEq

structure Report where
  status : Status
  payment : Option Output
  change : Option Output
  fee : Option Nat
  debit : Option Nat
  approved : Option Bytes
  deriving DecidableEq

def Limit := 21000000 * 100000000

-- P1. One payee, one independently established change output, no extras.
def PaymentIntegrity (i : Instruction) (e : Evidence) (t : Facts) (r : Report) : Prop :=
  ∃ c : Output, e.changeScript = some c.script ∧ c.script ≠ i.recipient.script ∧
    0 < i.recipient.sats ∧ 0 < c.sats ∧ r.payment = some i.recipient ∧ r.change = some c ∧
    (t.outputs = [i.recipient, c] ∨ t.outputs = [c, i.recipient])

-- P2. Additive equalities prevent truncated natural subtraction hiding a deficit.
def Conservation (t : Facts) (e : Evidence) (r : Report) : Prop :=
  ∃ (values : List Nat) (c : Output) (fee debit : Nat),
    values.length = t.refs.length ∧
    (∀ pair ∈ t.refs.zip values, e.coin pair.1 = some pair.2 ∧ 0 < pair.2) ∧
    values.sum ≤ Limit ∧ r.change = some c ∧ r.fee = some fee ∧ r.debit = some debit ∧
    values.sum = (t.outputs.map Output.sats).sum + fee ∧ values.sum = c.sats + debit

-- P3. Binding to an ordered list also excludes unauthorized substitutions.
def Authority (i : Instruction) (e : Evidence) (t : Facts) (r : Report) : Prop :=
  e.authenticated = true ∧ e.fresh = true ∧ t.network = i.network ∧
  t.refs = i.allowed ∧ t.refs.Nodup ∧ 1 ≤ t.refs.length ∧ t.refs.length ≤ 3 ∧
  t.version = 2 ∧ t.locktime = 0 ∧ t.emptyScripts = true ∧
  t.sequences = List.replicate t.refs.length 4294967295 ∧
  ∃ fee debit, r.fee = some fee ∧ r.debit = some debit ∧
    fee ≤ i.feeCap ∧ debit ≤ i.debitCap

-- P4. Independent reading of the emitted summary must recover every displayed
-- fact, including the distinction between absent and zero. No approval bytes shown.
structure View where
  network : Bytes
  status : Status
  payment : Option Output
  change : Option Output
  fee : Option Nat
  debit : Option Nat

def Presentation (network : Bytes) (r : Report) (rendered : Bytes)
    (readView : Bytes → Option View) : Prop :=
  readView rendered = some ⟨network,r.status,r.payment,r.change,r.fee,r.debit⟩

-- P5. Events refer to one attempt. Check the exact signed bytes that would
-- be submitted. The Bitcoin oracle checks every witness against the bound coin.
structure Execution where
  requested : Option Bytes
  returned : Option Bytes
  submitted : Option Bytes

def ExecutionIntegrity (t : Facts) (e : Evidence) (r : Report) (x : Execution)
    (strip : Bytes → Option Bytes) (allSignatures : Evidence → Bytes → Prop) : Prop :=
  (∀ u, x.requested = some u → r.status = .matched ∧ r.approved = some u ∧ u = t.raw) ∧
  (∀ s, x.submitted = some s → x.requested = some t.raw ∧ x.returned = some s ∧
    strip s = some t.raw ∧ allSignatures e s)

-- A candidate that always refuses cannot implement this specification.
def Valid (i : Instruction) (e : Evidence) (t : Facts) (r : Report) : Prop :=
  PaymentIntegrity i e t r ∧ Conservation t e r ∧ Authority i e t r

def DecisionContract (i : Instruction) (e : Evidence) (t : Facts) (r : Report) : Prop :=
  (r.status = .matched → Valid i e t r ∧ r.approved = some t.raw) ∧
  (r.status ≠ .matched → r.approved = none) ∧
  ((∃ witness, Valid i e t witness) → r.status = .matched)

-- Reference decoding and validation functions must be fixed independently of
-- the candidate. A malformed or unsupported input must never reach the signer.
def PaymentContract (decode : Bytes → Option Facts)
    (readView : Bytes → Option View) (strip : Bytes → Option Bytes)
    (allSignatures : Evidence → Bytes → Prop)
    (i : Instruction) (e : Evidence) (raw rendered : Bytes)
    (r : Report) (x : Execution) : Prop :=
  Presentation i.network r rendered readView ∧
  match decode raw with
  | none => r.status ≠ .matched ∧ r.approved = none ∧
            x.requested = none ∧ x.submitted = none
  | some t => t.raw = raw ∧ DecisionContract i e t r ∧
              ExecutionIntegrity t e r x strip allSignatures

end Aegis.Payment
