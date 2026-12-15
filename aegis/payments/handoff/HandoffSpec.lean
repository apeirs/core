-- Candidate specification, separate from the implementation and its proofs.
namespace Aegis.Handoff

abbrev Message := List UInt8  -- complete ordered frames including padding
inductive Request where
  | input (i : Nat)
  | output (i : Nat)
  | metadata
  | priorInput (i : Nat)
  | priorOutput (i : Nat)
  | confirmOutput
  | confirmTotal
  deriving DecidableEq

-- Validated independently before SignTx. Scope is the #233 two-input payment.
structure Approval where
  epoch : Nat
  txid : Message  -- funding id in display byte order
  priorHash : Fin 2 → Message
  priorIndex : Fin 2 → Nat
  priorScript : Fin 3 → Message
  changeFirst : Bool

-- Canonical protobuf for this profile. All scalars fit in 64 bits.
def varAux : Nat → Nat → Message
  | 0, _ => []
  | n+1, v => if v < 128 then [v.toUInt8]
    else (128 + v % 128).toUInt8 :: varAux n (v / 128)

def num (i v : Nat) := varAux 10 (8*i) ++ varAux 10 v
def blob (i : Nat) (b : Message) := varAux 10 (8*i+2) ++ varAux 10 b.length ++ b
def path (tag branch i : Nat) : Message :=
  [2147483732,2147483649,2147483648,branch,i].flatMap (num tag)

-- All profile messages have at most two USB-format packets on emulator UDP.
def packet (kind : UInt8) (b : Message) : Message :=
  let body := [35,35,0,kind,0,0,0,b.length.toUInt8] ++ b
  let count := if body.length ≤ 63 then 63 else 126
  let padded := body ++ List.replicate (count-body.length) 0
  [63] ++ padded.take 63 ++ (if count = 63 then [] else [63] ++ padded.drop 63)

def Approval.start (_ : Approval) : Message :=
  packet 15 (num 1 2 ++ num 2 2 ++ blob 3 "Regtest".toUTF8.data.toList ++
    num 4 2 ++ num 5 0 ++ num 11 0 ++ num 12 0 ++ num 13 1)

def ack (field : Nat) (b : Message) := packet 22 (blob 1 (blob field b))

def pay : Message := ack 5 (blob 1
  "bcrt1qqypqxpq9qcrsszg2pvxq6rs0zqg3yyc5phstwt".toUTF8.data.toList ++
  num 3 50000 ++ num 4 0)
def change : Message := ack 5 (path 2 1 1 ++ num 3 149000 ++ num 4 4)

def Approval.answer (a : Approval) : Request → Option Message
  | .input i => if i < 2 then some (ack 2 (path 1 0 i ++ blob 2 a.txid ++ num 3 (i+1) ++
      num 5 4294967295 ++ num 6 3 ++ num 8 (if i = 0 then 120000 else 80000) ++ num 20 0))
    else none
  | .output i => if i < 2 then some (if (i == 0) == a.changeFirst then change else pay) else none
  | .metadata => some (packet 22 (blob 1 (num 1 2 ++ num 4 0 ++ num 6 2 ++ num 7 3 ++ num 9 0)))
  | .priorInput i => if h : i < 2 then some (ack 2 (blob 2 (a.priorHash ⟨i,h⟩) ++
      num 3 (a.priorIndex ⟨i,h⟩) ++ blob 4 [] ++ num 5 4294967293 ++ num 6 0 ++ num 20 0))
    else none
  | .priorOutput i => if h : i < 3 then some (ack 3 (num 1
      (if i = 0 then 9999799000 else if i = 1 then 120000 else 80000) ++
      blob 2 (a.priorScript ⟨i,h⟩))) else none
  | .confirmOutput | .confirmTotal => some (packet 27 [])

open Request
def previous : List Request :=
  [.metadata, .priorInput 0, .priorInput 1, .priorOutput 0, .priorOutput 1, .priorOutput 2]

def schedule (a : Approval) : List Request :=
  [.input 0, .input 1, .output 0] ++
  (if a.changeFirst then [.output 1, .confirmOutput, .confirmOutput]
   else [.confirmOutput, .confirmOutput, .output 1]) ++
  [.confirmTotal, .input 0] ++ previous ++ [.input 1] ++ previous ++
  [.input 0, .input 1, .output 0, .output 1, .input 0, .input 1]

-- Input from a trusted, fail-closed parser. Result bytes remain available
-- to the separate assembly and signature checker. They confer no authority.
inductive Event where
  | offer (epoch : Nat) (bytes : Message)
  | ask (epoch : Nat) (key : Request) (result : Message)
  | finish (epoch : Nat) (result : Message)
  | abort  -- invalid frame, cancellation, I/O error or invalidated approval

inductive Phase where
  | start
  | waiting (todo : List Request)
  | pending (key : Request) (todo : List Request)
  | closed

-- Independent reference semantics. An error consumes the session forever.
-- Only 'some' outputs cross the host boundary.
def reference (a : Approval) : Phase → Event → Phase × Option Message
  | .start, .offer e b =>
    if e = a.epoch ∧ b = a.start then (.waiting (schedule a), some b) else (.closed, none)
  | .waiting (k :: ks), .ask e q _ =>
    if e = a.epoch ∧ k = q then (.pending k ks, none) else (.closed, none)
  | .pending k ks, .offer e b =>
    if e = a.epoch ∧ a.answer k = some b then (.waiting ks, some b) else (.closed, none)
  | _, _ => (.closed, none)

-- Preserve timing, including every silent step. No acceptance or finish hypothesis.
def observe {S : Type} (step : S → Event → S × Option Message) :
    S → List Event → List (Option Message)
  | _, [] => []
  | s, x :: xs =>
    let (t, out) := step s x
    out :: observe step t xs

def AllPrefixes {S : Type} (init : Approval → S)
    (step : Approval → S → Event → S × Option Message) : Prop :=
  ∀ (a : Approval) (history : List Event),
    observe (step a) (init a) history = observe (reference a) .start history

-- Also quantify over an arbitrary earliest release, including a nonterminal
-- request. The final event is an incoming observation, never a send.
def BeforeRelease {S : Type} (init : Approval → S)
    (step : Approval → S → Event → S × Option Message) : Prop :=
  ∀ (a : Approval) (history : List Event) (e : Nat) (k : Request) (payload : Message),
    observe (step a) (init a) (history ++ [.ask e k payload]) =
      observe (reference a) .start history ++ [none]

end Aegis.Handoff
