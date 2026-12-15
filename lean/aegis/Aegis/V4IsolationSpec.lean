namespace Aegis

/-- Funding-time isolated state (`aegis/threat-model.md` §The 2027 target):
    `reserveSats` is locked under owner-only credentials outside the agent coalition;
    `operatingSats` is the remaining opening value exposed to current and former agents. -/
structure IsolatedState where
  reserveSats : Nat
  operatingSats : Nat
  elapsedBlocks : Nat
  handoverCount : Nat
  deriving Repr, DecidableEq

/-- Physical transitions available when reserve keys and reserve approvals remain outside the agent coalition.
    Transitions are defined purely by physical spending authority on the operating pool, never by presupposing the conclusion. -/
inductive IsolatedStep : IsolatedState → IsolatedState → Prop
  | operatingSpend (s : IsolatedState) (debitInclFee : Nat) :
      debitInclFee ≤ s.operatingSats →
      IsolatedStep s { s with operatingSats := s.operatingSats - debitInclFee }
  | agentHandover (s : IsolatedState) :
      IsolatedStep s { s with handoverCount := s.handoverCount + 1 }
  | advanceBlocks (s : IsolatedState) (delta : Nat) :
      IsolatedStep s { s with elapsedBlocks := s.elapsedBlocks + delta }

/-- Multi-step reachable execution trace under arbitrary withheld, copied, or reordered operating orders. -/
inductive IsolatedReachable : IsolatedState → IsolatedState → Prop
  | refl (s : IsolatedState) : IsolatedReachable s s
  | step {s₁ s₂ s₃ : IsolatedState} :
      IsolatedReachable s₁ s₂ → IsolatedStep s₂ s₃ → IsolatedReachable s₁ s₃

/-- Locked Obligation V4: Across every reachable trace (including spends, handovers, and 180-day block advances),
    the isolated reserve is preserved exactly and total opening-balance loss never exceeds the initial operating allocation. -/
def V4ReserveIsolationStmt : Prop :=
  ∀ (s₀ s : IsolatedState),
    IsolatedReachable s₀ s →
    s.reserveSats = s₀.reserveSats ∧
    s.operatingSats ≤ s₀.operatingSats ∧
    (s₀.reserveSats + s₀.operatingSats) - (s.reserveSats + s.operatingSats) ≤ s₀.operatingSats

end Aegis
