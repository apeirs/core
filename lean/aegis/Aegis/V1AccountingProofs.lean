import Aegis.V1AccountingSpec

namespace Aegis

private theorem elem_append_iff (x : Nat) (a b : List Nat) :
    List.elem x (a ++ b) = (List.elem x a || List.elem x b) := by
  induction a with
  | nil => simp
  | cons h t ih =>
    simp only [List.cons_append, List.elem]
    cases (x == h)
    · exact ih
    · rfl

private theorem noDup_append_left (a b : List Nat) :
    noDup (a ++ b) = true → noDup a = true := by
  induction a with
  | nil => intro _; rfl
  | cons h t ih =>
    intro hnd
    unfold noDup at hnd ⊢
    have hcons : (h :: t) ++ b = h :: (t ++ b) := rfl
    rw [hcons] at hnd
    dsimp only at hnd
    rw [Bool.and_eq_true, Bool.not_eq_true'] at hnd ⊢
    rw [elem_append_iff, Bool.or_eq_false_iff] at hnd
    exact ⟨hnd.1.1, ih hnd.2⟩

private theorem nat_max_le_left (a b : Nat) : a ≤ Nat.max a b := by
  simp [Nat.max_def]
  split <;> omega

private theorem nat_max_le_right (a b : Nat) : b ≤ Nat.max a b := by
  simp [Nat.max_def]
  split <;> omega

private theorem nat_max_eq_right {a b : Nat} (h : a ≤ b) : Nat.max a b = b := by
  simp [Nat.max_def]
  omega

private theorem nat_max_eq_left {a b : Nat} (h : b ≤ a) : Nat.max a b = a := by
  simp [Nat.max_def]
  omega

theorem v1_max_pending_exact : V1MaxPendingExactStmt := by
  intro used menu
  induction menu generalizing used with
  | nil =>
    intro hClean
    constructor
    · intro picked hFeas
      cases hFeas.1
      exact Nat.le_refl 0
    · refine ⟨[], ⟨IsSublist.nil, ?_⟩, rfl⟩
      simpa [allInputs] using hClean
  | cons o rest ih =>
    intro hClean
    obtain ⟨hSkipBound, skipWitness, hSkipFeas, hSkipEq⟩ := ih used hClean
    have hSkipSub : Feasible used (o :: rest) skipWitness :=
      ⟨IsSublist.skip o hSkipFeas.1, hSkipFeas.2⟩
    constructor
    · intro picked hFeas
      cases hFeas.1 with
      | skip _ hSub =>
        have hB := hSkipBound picked ⟨hSub, hFeas.2⟩
        unfold maxPending
        cases noDup (used ++ orderInputs o)
        · simpa using hB
        · simpa using Nat.le_trans hB (nat_max_le_left _ _)
      | @cons _ tail _ hSub =>
        have hAssoc : noDup ((used ++ orderInputs o) ++ allInputs tail) = true := by
          simpa [allInputs, List.append_assoc] using hFeas.2
        have hFresh : noDup (used ++ orderInputs o) = true :=
          noDup_append_left (used ++ orderInputs o) (allInputs tail) hAssoc
        have hTailBound := (ih (used ++ orderInputs o) hFresh).1 tail ⟨hSub, hAssoc⟩
        unfold maxPending
        rw [hFresh]
        simpa [subsetDebit] using
          Nat.le_trans (Nat.add_le_add_left hTailBound (orderDebit o)) (nat_max_le_right _ _)
    · unfold maxPending
      cases hFresh : noDup (used ++ orderInputs o)
      · exact ⟨skipWitness, hSkipSub, by simpa using hSkipEq⟩
      · obtain ⟨_, takeWitness, hTakeFeas, hTakeEq⟩ := ih (used ++ orderInputs o) hFresh
        have hTakeSub : Feasible used (o :: rest) (o :: takeWitness) := by
          refine ⟨IsSublist.cons o hTakeFeas.1, ?_⟩
          simpa [allInputs, List.append_assoc] using hTakeFeas.2
        dsimp only [ite_true]
        by_cases hLe : maxPending used rest ≤ orderDebit o + maxPending (used ++ orderInputs o) rest
        · refine ⟨o :: takeWitness, hTakeSub, ?_⟩
          simp only [subsetDebit, hTakeEq]
          exact (nat_max_eq_right hLe).symm
        · have hGe : orderDebit o + maxPending (used ++ orderInputs o) rest ≤ maxPending used rest :=
            Nat.le_of_not_le hLe
          refine ⟨skipWitness, hSkipSub, ?_⟩
          rw [hSkipEq]
          exact (nat_max_eq_left hGe).symm

/-- Distinguishing control for V1 (`aegis/trial.md` Cases A, B, K, M). -/
theorem v1_trial_accounting_controls :
    let candP : Order := ⟨10, 2, [], 60000, 29000⟩
    let orderOA : Order := ⟨11, 1, [], 40000, 0⟩
    let orderOB : Order := ⟨12, 2, [], 60000, 20000⟩
    beforeExposure 0 [orderOA] = 40000 ∧
    ifAuthorizedExposure 0 candP [orderOA] = 71000 ∧
    furtherIfConfirmed candP [orderOA] = 40000 ∧
    minRetained 1000000 candP [orderOA] = 929000 ∧
    beforeExposure 0 [orderOB] = 40000 ∧
    ifAuthorizedExposure 0 candP [orderOB] = 40000 ∧
    furtherIfConfirmed candP [orderOB] = 0 ∧
    minRetained 1000000 candP [orderOB] = 960000 ∧
    ifAuthorizedExposure 0 candP [] = 31000 ∧
    minRetained 1000000 candP [] = 969000 ∧
    ifAuthorizedExposure 40000 candP [] = 71000 ∧
    minRetained 960000 candP [] = 929000 := by
  decide

end Aegis
