import Agreement
import Bech
namespace Aegis.Wire.Link
open Intent

-- Payloads only. The message type and direction are fixed by the enclosing slot.
abbrev Row := Bytes × Bytes
structure Table where
  header : Bytes
  rows : List Row
  deriving DecidableEq

-- The largest scalar here is a u64. Ten groups suffice.
def groups : Nat → Nat → Bytes
  | 0, _ => []
  | n+1, v => if v < 128 then [UInt8.ofNat v]
              else UInt8.ofNat (128 + v % 128) :: groups n (v / 128)

def num (tag v : Nat) : Bytes := groups 10 (8 * tag) ++ groups 10 v
def blob (tag : Nat) (v : Bytes) : Bytes := groups 10 (8 * tag + 2) ++ groups 10 v.length ++ v

def account : List Nat := [2147483732,2147483649,2147483648]
def fundPath := account ++ [0,0]
def changePath := account ++ [1,0]
def path (tag : Nat) (ns : List Nat) : Bytes := ns.flatMap (num tag)

def request (kind : Nat) (details : Bytes) := num 1 kind ++ blob 2 details

def header (p : Plan) : Bytes :=
  num 1 (if p.change.isSome then 2 else 1) ++ num 2 1 ++
  blob 3 [84,101,115,116,110,101,116] ++ num 4 2 ++ num 5 0 ++
  num 11 0 ++ num 12 0 ++ num 13 1

def input (p : Plan) : Row :=
  (request 0 (num 1 0), blob 1 (blob 2 (path 1 fundPath ++ blob 2 p.prevIdWire.reverse ++
    num 3 p.prevIndex ++ num 5 4294967295 ++ num 6 3 ++ num 8 p.inputSats.toNat ++ num 20 0)))

def recipient (p : Plan) (addr : Bytes) : Row :=
  (request 1 (num 1 0), blob 1 (blob 5 (blob 1 addr ++ num 3 p.recipient.sats ++ num 4 0)))

def changeRow (q : Output) : Row :=
  (request 1 (num 1 1), blob 1 (blob 5 (path 2 changePath ++ num 3 q.sats ++ num 4 4)))

-- A previous transaction of the same restricted profile with one output.
def previous (p : Plan) (prev : Tx) : List Row :=
  let id := blob 2 p.prevIdWire.reverse
  let indexed := num 1 0 ++ id
  let spk := [0,20] ++ (le 20 prev.first.keyHash).reverse
  [(request 2 id, blob 1 (num 1 2 ++ num 4 0 ++ num 6 1 ++ num 7 1 ++ num 9 0)),
   (request 0 indexed, blob 1 (blob 2 (blob 2 prev.txidWire.reverse ++ num 3 prev.index ++
     blob 4 [] ++ num 5 4294967295))),
   (request 1 indexed, blob 1 (blob 3 (num 1 prev.first.sats ++ blob 2 spk)))]

def expected (p : Plan) (prev : Tx) (addr : Bytes) : Table :=
  ⟨header p, [input p, recipient p addr] ++ p.change.toList.map changeRow ++ previous p prev⟩

-- External, independently established functions. None means unavailable evidence.
structure Context where
  digest : Bytes → Option Bytes
  derived : List Nat → Option (BitVec 176)


def scriptOf (addr : Bytes) : Option (BitVec 176) :=
  (Bech.parse addr).map (fun k => script ⟨0,k⟩)

def linked (ctx : Context) (p : Plan) (prev : Tx) (addr : Bytes) : Bool :=
  decide (p.network = 1 ∧ p.prevIndex = 0 ∧ prev.second = none ∧
    ctx.digest (encode prev) = some p.prevIdWire ∧ prev.first.sats = p.inputSats.toNat ∧
    ctx.derived fundPath = some (script prev.first) ∧
    Bech.parse addr = some p.recipient.keyHash ∧
    addr.length = 42) &&
  match p.change with
  | none => true
  | some q => decide (ctx.derived changePath = some (script q))

def freeze (a : Instruction) (e : Evidence) (ctx : Context) (bs old addr : Bytes) : Option Table := do
  let p ← prepare a e bs
  let prev ← decode old
  if linked ctx p prev addr then some (expected p prev addr) else none

theorem freeze_iff (a : Instruction) (e : Evidence) (ctx : Context) (bs old addr : Bytes) (t : Table) :
    freeze a e ctx bs old addr = some t ↔
    ∃ p prev, prepare a e bs = some p ∧ valid prev = true ∧ encode prev = old ∧
      linked ctx p prev addr = true ∧ expected p prev addr = t := by
  constructor
  · intro h
    cases hp : prepare a e bs with
    | none => simp [freeze,hp] at h
    | some p =>
      cases hd : decode old with
      | none => simp [freeze,hp,hd] at h
      | some prev =>
        have ok := (exact_bytes old prev).mp hd
        by_cases good : linked ctx p prev addr = true
        · simp [freeze,hp,hd,good] at h
          exact ⟨p,prev,rfl,ok.1,ok.2,good,h⟩
        · simp [freeze,hp,hd,good] at h
  · rintro ⟨p,prev,hp,v,enc,good,rfl⟩
    simp [freeze,hp,(exact_bytes old prev).mpr ⟨v,enc⟩,good]

theorem destination (a : Instruction) (e : Evidence) (ctx : Context) (bs old addr : Bytes)
    (t : Table) (h : freeze a e ctx bs old addr = some t) :
    scriptOf addr = some a.target.script ∧
    a.target.script.toNat = readLE ((bs.drop 56).take 22).reverse ∧
    a.target.amount.toNat = readLE ((bs.drop 47).take 8) := by
  obtain ⟨p,prev,hp,_,_,good,_⟩ := (freeze_iff _ _ _ _ _ _ _).mp h
  have parsed := (of_decide_eq_true (Bool.and_eq_true_iff.mp good).1).2.2.2.2.2.2.1
  have sp : scriptOf addr = some (script p.recipient) := by
    unfold scriptOf
    rw [parsed]
    rfl
  have resp := recipient_answer _ _ _ _ hp
  have eq := resp.1
  simp only [answer,Option.some.injEq, Answer.recipient.injEq] at eq
  exact ⟨eq.2 ▸ sp,resp.2.2,resp.2.1⟩

#print axioms freeze_iff
#print axioms destination
end Aegis.Wire.Link
