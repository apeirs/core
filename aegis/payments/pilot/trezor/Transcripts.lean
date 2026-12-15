import Session
import Oracle
namespace Aegis.Wire.Link.Fixtures
open Intent Oracle
set_option maxRecDepth 16384
set_option maxHeartbeats 5000000

def intended : Instruction := ⟨⟨1,0x00140102030405060708090a0b0c0d0e0f1011121314,50000⟩,1000,51000⟩
def spk (b : Bytes) := script ⟨0,readLE b.reverse⟩
def prevId (bs : Bytes) := (bs.drop 5).take 32
-- The oracle independently checks the digest and CKDpub lookups outside Lean.
def ctx : Context where
  digest bs := if bs = onePrev then some (prevId oneRaw) else
               if bs = twoPrev then some (prevId twoRaw) else none
  derived path := if path = fundPath then some (spk fund) else
                  if path = changePath then some (spk Oracle.change) else none

def evidence (bs : Bytes) (amount : BitVec 64) : Evidence :=
  ⟨1,prevId bs,0,some amount,fun s => if s = spk Oracle.change then some true else none,true⟩
def one : Table := ⟨oneHeader, oneRows⟩
def two : Table := ⟨twoHeader, twoRows⟩

def trace (t : Table) : Trace := ⟨7,t.header,exchanges 7 t,[8,3]⟩

theorem conformance :
    freeze intended (evidence oneRaw 51000) ctx oneRaw onePrev address = some one ∧
    freeze intended (evidence twoRaw 200000) ctx twoRaw twoPrev address = some two := by
  decide +kernel

theorem positive :
    audit 7 one (trace one) = true ∧ audit 7 two (trace two) = true ∧
    audit 7 two { trace two with events := (exchanges 7 two).reverse ++ exchanges 7 two } = true := by
  decide +kernel

theorem holds :
    freeze intended (evidence twoRaw 200000) ctx twoRaw onePrev address = none ∧
    freeze intended (evidence twoRaw 199999) ctx twoRaw twoPrev address = none ∧
    freeze intended (evidence twoRaw 200000) ctx twoRaw twoPrev (address.set 41 0) = none ∧
    freeze intended (evidence twoRaw 200000) { ctx with derived := fun _ => none }
      twoRaw twoPrev address = none ∧
    freeze intended (evidence twoRaw 200000) { ctx with derived := fun _ => some (spk fund) }
      twoRaw twoPrev address = none := by
  decide +kernel

def add (ev : Event) : Trace := { trace two with events := ev :: exchanges 7 two }

theorem stops :
    audit 8 two (trace two) = false ∧
    audit 7 two (add .cancel) = false ∧
    audit 7 two { trace two with events := exchanges 6 two ++ exchanges 7 two } = false ∧
    audit 7 two (add (.exchange 7 (request 1 (num 1 2)) [])) = false ∧
    audit 7 two (add (.exchange 7 (request 1 (num 1 0)) [10,0])) = false ∧
    audit 7 two { trace two with finish := [] } = false ∧
    audit 7 two { trace two with header := oneHeader } = false ∧
    audit 7 two { trace two with events := (exchanges 7 two).tail } = false ∧
    audit 7 two { trace two with events := (List.replicate 6 (exchanges 7 two)).flatten } = false := by
  decide +kernel

#print axioms conformance
#print axioms positive
#print axioms holds
#print axioms stops
end Aegis.Wire.Link.Fixtures
