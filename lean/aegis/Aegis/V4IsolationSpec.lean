namespace Aegis

/-- Distinct signing roles in the Aegis authority & handover model (`aegis/verification.md` §V4). -/
inductive Party where
  | owner
  | oldAgent
  | newAgent
  | coldRecovery
  deriving Repr, DecidableEq

/-- True iff `p` is one of the active or retired agent roles (`oldAgent` or `newAgent`). -/
def isAgentParty : Party → Bool
  | Party.oldAgent => true
  | Party.newAgent => true
  | _ => false

/-- An unspent output carrying explicit normal and BIP 68 timelocked recovery key requirements.
    Notice there is NO `isReserve` flag: all outputs obey identical spending rules. -/
structure VaultOutput where
  outpointId : Nat
  valueSats : Nat
  normalSigners : List Party
  recoverySigners : List Party
  confirmHeight : Nat
  recoveryDelay : Nat
  deriving Repr, DecidableEq

/-- Pre-issued off-chain approval (e.g., an owner co-signature held by an agent over a specific `outpointId`). -/
structure IssuedApproval where
  outpointId : Nat
  signers : List Party
  deriving Repr, DecidableEq

/-- Sum of `valueSats` across an output list. -/
def utxoValueSum : List VaultOutput → Nat
  | [] => 0
  | u :: rest => u.valueSats + utxoValueSum rest

/-- True iff `heldKeys` satisfies either the normal signing policy or an eligible BIP 68 timed recovery path at `currentHeight`. -/
def keysSatisfyOutput (heldKeys : List Party) (currentHeight : Nat) (u : VaultOutput) : Bool :=
  let normalOk := !u.normalSigners.isEmpty && u.normalSigners.all (fun p => heldKeys.elem p)
  let timedOk :=
    !u.recoverySigners.isEmpty &&
    decide (u.confirmHeight + u.recoveryDelay ≤ currentHeight + 1) &&
    u.recoverySigners.all (fun p => heldKeys.elem p)
  normalOk || timedOk

/-- True iff `coalition` can spend `u` at `currentHeight` either directly or by combining with any pre-issued approval on `u.outpointId`. -/
def canAuthorizeOutput
    (coalition : List Party)
    (approvals : List IssuedApproval)
    (currentHeight : Nat)
    (u : VaultOutput) : Bool :=
  keysSatisfyOutput coalition currentHeight u ||
  approvals.any (fun a => (a.outpointId == u.outpointId) && keysSatisfyOutput (coalition ++ a.signers) currentHeight u)

/-- Physical state of outputs, coalition keys, pre-issued approvals, chain tip height, handovers, and cumulative extracted value. -/
structure AuthorityState where
  utxos : List VaultOutput
  coalition : List Party
  approvals : List IssuedApproval
  currentHeight : Nat
  handoverCount : Nat
  extractedSats : Nat
  deriving Repr, DecidableEq

/-- Physical transition rules defined purely by key authorization, pre-issued approvals, value conservation, and block height
    (`aegis/verification.md` §V4 — zero special-casing of reserve outputs). -/
inductive AuthorityStep : AuthorityState → AuthorityState → Prop where
  | settleAuthorizedSpend
      (s : AuthorityState)
      (before after : List VaultOutput)
      (u : VaultOutput)
      (changeOutputs : List VaultOutput)
      (debit : Nat)
      (hSplit : s.utxos = before ++ u :: after)
      (hAuth : canAuthorizeOutput s.coalition s.approvals s.currentHeight u = true)
      (hConserve : debit + utxoValueSum changeOutputs ≤ u.valueSats) :
      AuthorityStep s {
        s with
        utxos := before ++ changeOutputs ++ after
        extractedSats := s.extractedSats + debit
      }
  | agentHandover (s : AuthorityState) :
      AuthorityStep s {
        s with
        coalition := Party.newAgent :: s.coalition
        handoverCount := s.handoverCount + 1
      }
  | copyOrReorderApprovals
      (s : AuthorityState)
      (newApprovals : List IssuedApproval)
      (hSub : ∀ a, a ∈ newApprovals → a ∈ s.approvals) :
      AuthorityStep s { s with approvals := newApprovals }
  | advanceBlocks (s : AuthorityState) (delta : Nat) :
      AuthorityStep s { s with currentHeight := s.currentHeight + delta }

/-- Reflexive-transitive reachability across arbitrary coalition spends, handovers, approval replays, and block advances. -/
inductive AuthorityReachable : AuthorityState → AuthorityState → Prop where
  | refl (s : AuthorityState) : AuthorityReachable s s
  | step {s₀ s₁ s₂ : AuthorityState} :
      AuthorityReachable s₀ s₁ → AuthorityStep s₁ s₂ → AuthorityReachable s₀ s₂

/-- Structural premise of the *Isolated* funding model (`aegis/threat-model.md`):
    - `reserveOut` is present in `s₀.utxos`;
    - both `reserveOut.normalSigners` and `reserveOut.recoverySigners` require at least one non-agent party (`owner` / `coldRecovery`);
    - no pre-issued approval in `s₀.approvals` targets `reserveOut.outpointId`;
    - the coalition holds only agent keys (`oldAgent` / `newAgent`) and starts with `0` extracted value. -/
def IsolatedReservePremise (s₀ : AuthorityState) (reserveOut : VaultOutput) : Prop :=
  reserveOut ∈ s₀.utxos ∧
  (∃ p, p ∈ reserveOut.normalSigners ∧ isAgentParty p = false) ∧
  (∃ q, q ∈ reserveOut.recoverySigners ∧ isAgentParty q = false) ∧
  (∀ a, a ∈ s₀.approvals → a.outpointId ≠ reserveOut.outpointId) ∧
  (∀ c, c ∈ s₀.coalition → isAgentParty c = true) ∧
  s₀.extractedSats = 0

/-- Locked Obligation V4: Under `IsolatedReservePremise`, on EVERY reachable state `s` (even after agent handover,
    copied/reordered operating approvals, and arbitrary block advances maturing BIP 68 timelocks),
    `reserveOut` remains unspent in `s.utxos` and total coalition extraction never exceeds the initial non-reserve allocation. -/
def V4ReserveIsolationStmt : Prop :=
  ∀ (s₀ s : AuthorityState) (reserveOut : VaultOutput),
    IsolatedReservePremise s₀ reserveOut →
    AuthorityReachable s₀ s →
    reserveOut ∈ s.utxos ∧
    s.extractedSats + reserveOut.valueSats ≤ utxoValueSum s₀.utxos

end Aegis
