import Aegis.V4IsolationSpec

namespace Aegis

theorem v4_reserve_isolation : V4ReserveIsolationStmt := by
  intro s₀ s hReach
  induction hReach with
  | refl =>
    refine ⟨rfl, Nat.le_refl _, ?_⟩
    omega
  | step _ hStep ih =>
    obtain ⟨hRes, hOpLe, _hLoss⟩ := ih
    cases hStep with
    | operatingSpend debit hLe =>
      dsimp only
      refine ⟨hRes, ?_, ?_⟩
      · omega
      · omega
    | agentHandover =>
      dsimp only
      refine ⟨hRes, hOpLe, ?_⟩
      omega
    | advanceBlocks _ =>
      dsimp only
      refine ⟨hRes, hOpLe, ?_⟩
      omega

/-- Non-vacuity reachability witness for V4 (`aegis/verification.md` §V4). -/
theorem v4_reachable_handover_witness :
    let s₀ : IsolatedState := ⟨940000, 60000, 0, 0⟩
    ∃ sFinal : IsolatedState,
      IsolatedReachable s₀ sFinal ∧
      sFinal.reserveSats = 940000 ∧
      sFinal.operatingSats = 29000 ∧
      sFinal.handoverCount = 1 ∧
      sFinal.elapsedBlocks = 25920 := by
  dsimp only
  let s₀ : IsolatedState := ⟨940000, 60000, 0, 0⟩
  let s₁ : IsolatedState := { s₀ with operatingSats := s₀.operatingSats - 31000 }
  let s₂ : IsolatedState := { s₁ with handoverCount := s₁.handoverCount + 1 }
  let s₃ : IsolatedState := { s₂ with elapsedBlocks := s₂.elapsedBlocks + 25920 }
  refine ⟨s₃, ?_, rfl, ?_, rfl, Nat.zero_add 25920⟩
  · have hLe : 31000 ≤ s₀.operatingSats := by
      show 31000 ≤ 60000
      omega
    have h1 : IsolatedReachable s₀ s₁ :=
      IsolatedReachable.step (IsolatedReachable.refl s₀) (IsolatedStep.operatingSpend s₀ 31000 hLe)
    have h2 : IsolatedReachable s₀ s₂ :=
      IsolatedReachable.step h1 (IsolatedStep.agentHandover s₁)
    exact IsolatedReachable.step h2 (IsolatedStep.advanceBlocks s₂ 25920)
  · show 60000 - 31000 = 29000
    omega

end Aegis
