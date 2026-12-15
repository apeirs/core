import Protocol

namespace Aegis.Wire.Link
open Intent

-- An offline audit of a complete trace. The epoch is local, never a protobuf field.
inductive Event where
  | exchange (epoch : Nat) (ask reply : Bytes)
  | cancel
  deriving DecidableEq

structure Trace where
  epoch : Nat
  header : Bytes
  events : List Event
  finish : Bytes
  deriving DecidableEq

def reply (t : Table) (ask : Bytes) : Option Bytes :=
  match t.rows.filter (fun row => decide (row.1 = ask)) with
  | [row] => some row.2
  | _ => none

def allowed (epoch : Nat) (t : Table) : Event → Bool
  | .cancel => false
  | .exchange id ask ack => decide (id = epoch ∧ reply t ask = some ack)

def exchanges (id : Nat) (t : Table) : List Event :=
  t.rows.map (fun r => .exchange id r.1 r.2)

def audit (id : Nat) (t : Table) (s : Trace) : Bool :=
  decide (s.epoch = id ∧ s.header = t.header ∧ s.finish = [8,3] ∧ s.events.length ≤ 32) &&
  s.events.all (allowed id t) &&
  (exchanges id t).all (fun ev => decide (ev ∈ s.events))

theorem complete (id : Nat) (t : Table) (s : Trace) (ok : audit id t s = true) :
    s.epoch = id ∧ s.header = t.header ∧ s.finish = [8,3] ∧ s.events.length ≤ 32 ∧
    Event.cancel ∉ s.events ∧
    (∀ i req ack, Event.exchange i req ack ∈ s.events →
      i = id ∧ reply t req = some ack ∧ (req,ack) ∈ t.rows) ∧
    (∀ req ack, (req,ack) ∈ t.rows → Event.exchange id req ack ∈ s.events) := by
  simp only [audit, Bool.and_eq_true, List.all_eq_true] at ok
  obtain ⟨⟨base,good⟩,cover⟩ := ok
  obtain ⟨ep,h,f,n⟩ := of_decide_eq_true base
  refine ⟨ep,h,f,n,fun hc => Bool.false_ne_true (good _ hc),?_,?_⟩
  · intro i req ack ha
    have g := good _ ha
    simp only [allowed,decide_eq_true_eq] at g
    refine ⟨g.1,g.2,?_⟩
    have hr := g.2
    unfold reply at hr
    split at hr
    · rename_i row eq
      have mem : row ∈ t.rows.filter (fun r => decide (r.1 = req)) := by rw [eq]; simp
      obtain ⟨ht,he⟩ := List.mem_filter.mp mem
      rw [← of_decide_eq_true he, ← Option.some.inj hr]
      exact ht
    · contradiction
  · intro req ack hr
    exact of_decide_eq_true (cover _ (List.mem_map.mpr ⟨(req,ack),hr,rfl⟩))

theorem repeated (id : Nat) (t : Table) (s : Trace) (ok : audit id t s = true)
    (i j : Nat) (req x y : Bytes)
    (hx : Event.exchange i req x ∈ s.events) (hy : Event.exchange j req y ∈ s.events) :
    i = j ∧ x = y := by
  have all := (complete _ _ _ ok).2.2.2.2.2.1
  have u := all _ _ _ hx
  have v := all _ _ _ hy
  exact ⟨u.1.trans v.1.symm,Option.some.inj (u.2.1.symm.trans v.2.1)⟩

def check (id : Nat) (a : Instruction) (e : Evidence) (ctx : Context)
    (bs old addr : Bytes) (s : Trace) : Bool :=
  (freeze a e ctx bs old addr).any (fun t => audit id t s)

theorem checked (id : Nat) (a : Instruction) (e : Evidence) (ctx : Context)
    (bs old addr : Bytes) (s : Trace) (ok : check id a e ctx bs old addr s = true) :
    ∃ p prev, prepare a e bs = some p ∧ encode p.tx = bs ∧ encode prev = old ∧
      linked ctx p prev addr = true ∧ scriptOf addr = some a.target.script ∧
      s.header = header p ∧
      Event.exchange id (request 1 (num 1 0))
        (blob 1 (blob 5 (blob 1 addr ++ num 3 a.target.amount.toNat ++ num 4 0))) ∈ s.events ∧
      ∀ i req ack, Event.exchange i req ack ∈ s.events →
        i = id ∧ (req,ack) ∈ (expected p prev addr).rows := by
  cases hf : freeze a e ctx bs old addr with
  | none => simp [check,hf] at ok
  | some t =>
    simp [check,hf] at ok
    have parsed := (destination _ _ _ _ _ _ _ hf).1
    obtain ⟨p,prev,hp,_,enc,l,rfl⟩ := (freeze_iff _ _ _ _ _ _ _).mp hf
    obtain ⟨_,hdr,_,_,_,every,cover⟩ := complete _ _ _ ok
    have eq := (recipient_answer _ _ _ _ hp).1
    simp only [answer, Option.some.injEq, Answer.recipient.injEq] at eq
    refine ⟨p,prev,hp,((plan_iff _ _ _ _).mp hp).2.1,enc,l,parsed,hdr,?_,?_⟩
    · rw [← eq.1]
      exact cover _ _ (by simp [expected,recipient])
    · intro i req ack h
      exact ⟨(every _ _ _ h).1,(every _ _ _ h).2.2⟩

#print axioms complete
#print axioms repeated
#print axioms checked
end Aegis.Wire.Link
