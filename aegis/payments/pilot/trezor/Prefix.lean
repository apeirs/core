import Transcripts
namespace Aegis.Wire.Link

-- Pure prediction for an unfinished transcript. The caller owns the immutable epoch,
-- table and append-only history. No response after cancellation, close or exhaustion.
def predict (id : Nat) (t : Table) (s : Trace) (req : Bytes) : Option Bytes :=
  if s.epoch = id ∧ s.header = t.header ∧ s.finish = [] ∧ s.events.length < 32 ∧
      s.events.all (allowed id t) = true then reply t req else none

theorem before_reply (id : Nat) (t : Table) (s : Trace) (req ack : Bytes)
    (h : predict id t s req = some ack) :
    s.epoch = id ∧ s.header = t.header ∧ s.finish = [] ∧ s.events.length < 32 ∧
    Event.cancel ∉ s.events ∧ (req,ack) ∈ t.rows ∧
    (∀ i r b, Event.exchange i r b ∈ s.events →
      i = id ∧ reply t r = some b ∧ (r = req → b = ack)) := by
  unfold predict at h
  split at h
  · rename_i ok
    obtain ⟨ep,hd,fin,n,vs⟩ := ok
    rw [List.all_eq_true] at vs
    refine ⟨ep,hd,fin,n,fun hc => Bool.false_ne_true (vs _ hc),?_,?_⟩
    · unfold reply at h
      split at h
      · rename_i row eq
        have mem : row ∈ t.rows.filter (fun r => decide (r.1 = req)) := by rw [eq]; simp
        obtain ⟨ht,he⟩ := List.mem_filter.mp mem
        rw [← of_decide_eq_true he, ← Option.some.inj h]
        exact ht
      · contradiction
    · intro i r b hx
      have g := vs _ hx
      simp only [allowed,decide_eq_true_eq] at g
      refine ⟨g.1,g.2,?_⟩
      rintro rfl
      exact Option.some.inj (g.2.symm.trans h)
  · contradiction

open Fixtures
def initial : Trace := ⟨7,two.header,[],[]⟩

theorem stopping :
    predict 7 two initial (request 0 (num 1 0)) = some (Oracle.twoRows[0]'(by decide)).2 ∧
    predict 7 two initial (request 0 (num 1 1)) = none ∧
    predict 7 two initial (request 0 (num 1 0) ++ [26,0]) = none ∧
    predict 7 two { initial with events := [.cancel] } (request 0 (num 1 0)) = none ∧
    predict 7 two (trace two) (request 0 (num 1 0)) = none ∧
    predict 8 two initial (request 0 (num 1 0)) = none := by
  decide +kernel

#print axioms before_reply
#print axioms stopping
end Aegis.Wire.Link
