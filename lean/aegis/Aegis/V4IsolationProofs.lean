import Aegis.V4IsolationSpec

namespace Aegis

private theorem utxoValueSum_append (a b : List VaultOutput) :
    utxoValueSum (a ++ b) = utxoValueSum a + utxoValueSum b := by
  induction a with
  | nil => simp [utxoValueSum]
  | cons u rest ih =>
    have hcons : (u :: rest) ++ b = u :: (rest ++ b) := rfl
    rw [hcons, utxoValueSum, utxoValueSum, ih]
    omega

private theorem utxoValueSum_mem_le {u : VaultOutput} {xs : List VaultOutput} (hMem : u ∈ xs) :
    u.valueSats ≤ utxoValueSum xs := by
  induction xs with
  | nil => cases hMem
  | cons x rest ih =>
    simp only [List.mem_cons] at hMem
    rcases hMem with rfl | hTail
    · simp [utxoValueSum]
    · have h := ih hTail
      simp [utxoValueSum]
      omega

private theorem elem_true_iff_mem {p : Party} {xs : List Party} :
    xs.elem p = true ↔ p ∈ xs := by
  induction xs with
  | nil => simp [List.elem]
  | cons x rest ih =>
    simp only [List.elem, List.mem_cons]
    by_cases hEq : (p == x) = true
    · have hp : p = x := eq_of_beq hEq
      subst hp
      simp
    · have hBeqF : (p == x) = false := Bool.eq_false_iff.mpr hEq
      have hNe : p ≠ x := by
        intro h
        subst h
        simp at hBeqF
      simp only [hBeqF, false_or, hNe]
      exact ih

private theorem all_true_mem {p : Party} {xs : List Party} {f : Party → Bool}
    (hAll : xs.all f = true) (hMem : p ∈ xs) : f p = true := by
  induction xs with
  | nil => cases hMem
  | cons x rest ih =>
    simp only [List.all, Bool.and_eq_true] at hAll
    simp only [List.mem_cons] at hMem
    rcases hMem with rfl | hTail
    · exact hAll.1
    · exact ih hAll.2 hTail

private theorem keysSatisfy_of_normal {held : List Party} {curH : Nat} {u : VaultOutput}
    (hNorm : (!u.normalSigners.isEmpty && u.normalSigners.all (fun p => held.elem p)) = true) :
    keysSatisfyOutput held curH u = true := by
  unfold keysSatisfyOutput
  dsimp only
  rw [hNorm]
  rfl

private theorem keysSatisfy_false_for_agents
    (held : List Party) (curH : Nat) (r : VaultOutput)
    (hAgents : ∀ c, c ∈ held → isAgentParty c = true)
    (hNorm : ∃ p, p ∈ r.normalSigners ∧ isAgentParty p = false)
    (hRec : ∃ q, q ∈ r.recoverySigners ∧ isAgentParty q = false) :
    keysSatisfyOutput held curH r = false := by
  unfold keysSatisfyOutput
  dsimp only
  apply Bool.eq_false_iff.mpr
  intro hOr
  simp only [Bool.or_eq_true, Bool.and_eq_true] at hOr
  rcases hOr with ⟨_, hNormAll⟩ | ⟨⟨_, _⟩, hRecAll⟩
  · obtain ⟨p, hpMem, hpNonAgent⟩ := hNorm
    have hElem : held.elem p = true := all_true_mem hNormAll hpMem
    have hInHeld : p ∈ held := elem_true_iff_mem.mp hElem
    have hIsAg := hAgents p hInHeld
    rw [hIsAg] at hpNonAgent
    contradiction
  · obtain ⟨q, hqMem, hqNonAgent⟩ := hRec
    have hElem : held.elem q = true := all_true_mem hRecAll hqMem
    have hInHeld : q ∈ held := elem_true_iff_mem.mp hElem
    have hIsAg := hAgents q hInHeld
    rw [hIsAg] at hqNonAgent
    contradiction

private theorem any_approval_false
    (coalition : List Party) (apps : List IssuedApproval) (curH : Nat) (r : VaultOutput)
    (hNoApp : ∀ a, a ∈ apps → a.outpointId ≠ r.outpointId) :
    apps.any (fun a => (a.outpointId == r.outpointId) && keysSatisfyOutput (coalition ++ a.signers) curH r) = false := by
  induction apps with
  | nil => rfl
  | cons a rest ih =>
    have hNe : a.outpointId ≠ r.outpointId := hNoApp a (List.Mem.head _)
    have hBeqF : (a.outpointId == r.outpointId) = false := beq_false_of_ne hNe
    have hTail : ∀ b, b ∈ rest → b.outpointId ≠ r.outpointId :=
      fun b hb => hNoApp b (List.Mem.tail _ hb)
    simp [List.any, hBeqF, ih hTail]

private theorem reserve_unspendable_by_coalition
    (s : AuthorityState) (r : VaultOutput)
    (hAgents : ∀ c, c ∈ s.coalition → isAgentParty c = true)
    (hNorm : ∃ p, p ∈ r.normalSigners ∧ isAgentParty p = false)
    (hRec : ∃ q, q ∈ r.recoverySigners ∧ isAgentParty q = false)
    (hNoApp : ∀ a, a ∈ s.approvals → a.outpointId ≠ r.outpointId) :
    canAuthorizeOutput s.coalition s.approvals s.currentHeight r = false := by
  unfold canAuthorizeOutput
  rw [keysSatisfy_false_for_agents s.coalition s.currentHeight r hAgents hNorm hRec]
  rw [any_approval_false s.coalition s.approvals s.currentHeight r hNoApp]
  rfl

private theorem v4_invariant
    (s₀ s : AuthorityState) (r : VaultOutput)
    (hPrem : IsolatedReservePremise s₀ r)
    (hReach : AuthorityReachable s₀ s) :
    r ∈ s.utxos ∧
    (∀ a, a ∈ s.approvals → a.outpointId ≠ r.outpointId) ∧
    (∀ c, c ∈ s.coalition → isAgentParty c = true) ∧
    s.extractedSats + utxoValueSum s.utxos ≤ utxoValueSum s₀.utxos := by
  obtain ⟨hMem0, hNorm, hRec, hNoApp0, hCoal0, hExt0⟩ := hPrem
  induction hReach with
  | refl =>
    refine ⟨hMem0, hNoApp0, hCoal0, ?_⟩
    omega
  | @step s₁ s₂ _ hStep ih =>
    obtain ⟨hMem, hNoApp, hCoal, hSumLe⟩ := ih
    cases hStep with
    | settleAuthorizedSpend before after u changeOutputs debit hSplit hAuth hConserve =>
      dsimp only
      have hNe : r ≠ u := by
        intro hEq
        subst hEq
        have hF := reserve_unspendable_by_coalition s₁ r hCoal hNorm hRec hNoApp
        rw [hF] at hAuth
        contradiction
      have hMemNext : r ∈ before ++ changeOutputs ++ after := by
        rw [hSplit] at hMem
        simp only [List.mem_append, List.mem_cons] at hMem ⊢
        rcases hMem with hLeft | (hEq | hRight)
        · exact Or.inl (Or.inl hLeft)
        · exact absurd hEq hNe
        · exact Or.inr hRight
      have hSumNext : (s₁.extractedSats + debit) + utxoValueSum (before ++ changeOutputs ++ after) ≤ utxoValueSum s₀.utxos := by
        have hSplitSum : utxoValueSum s₁.utxos = utxoValueSum before + u.valueSats + utxoValueSum after := by
          rw [hSplit, utxoValueSum_append]
          simp [utxoValueSum]
          omega
        have hNextUtxo : utxoValueSum (before ++ changeOutputs ++ after) =
            utxoValueSum before + utxoValueSum changeOutputs + utxoValueSum after := by
          rw [utxoValueSum_append, utxoValueSum_append]
        omega
      exact ⟨hMemNext, hNoApp, hCoal, hSumNext⟩
    | agentHandover =>
      dsimp only
      have hCoalNext : ∀ c, c ∈ Party.newAgent :: s₁.coalition → isAgentParty c = true := by
        intro c hc
        simp only [List.mem_cons] at hc
        rcases hc with rfl | hTail
        · rfl
        · exact hCoal c hTail
      exact ⟨hMem, hNoApp, hCoalNext, hSumLe⟩
    | copyOrReorderApprovals newApps hSub =>
      dsimp only
      have hNoAppNext : ∀ a, a ∈ newApps → a.outpointId ≠ r.outpointId :=
        fun a ha => hNoApp a (hSub a ha)
      exact ⟨hMem, hNoAppNext, hCoal, hSumLe⟩
    | advanceBlocks _ =>
      dsimp only
      exact ⟨hMem, hNoApp, hCoal, hSumLe⟩

theorem v4_reserve_isolation : V4ReserveIsolationStmt := by
  intro s₀ s reserveOut hPrem hReach
  obtain ⟨hMem, _, _, hSumLe⟩ := v4_invariant s₀ s reserveOut hPrem hReach
  have hResLe : reserveOut.valueSats ≤ utxoValueSum s.utxos := utxoValueSum_mem_le hMem
  exact ⟨hMem, by omega⟩

/-- Distinguishing positive reachability + timed-path control (`aegis/verification.md` §V4). -/
theorem v4_reachable_handover_witness :
    let reserveR : VaultOutput := ⟨0, 940000, [Party.owner], [Party.coldRecovery], 100000, 12960⟩
    let opB : VaultOutput := ⟨2, 60000, [Party.owner, Party.oldAgent], [Party.coldRecovery], 100000, 12960⟩
    let appB : IssuedApproval := ⟨2, [Party.owner]⟩
    let s₀ : AuthorityState := ⟨[reserveR, opB], [Party.oldAgent], [appB], 100000, 0, 0⟩
    IsolatedReservePremise s₀ reserveR ∧
    canAuthorizeOutput [Party.coldRecovery] [] 112958 reserveR = false ∧
    canAuthorizeOutput [Party.coldRecovery] [] 112959 reserveR = true ∧
    ∃ sFinal : AuthorityState,
      AuthorityReachable s₀ sFinal ∧
      reserveR ∈ sFinal.utxos ∧
      sFinal.extractedSats = 60000 ∧
      sFinal.handoverCount = 1 ∧
      sFinal.currentHeight = 125920 := by
  dsimp only
  let reserveR : VaultOutput := ⟨0, 940000, [Party.owner], [Party.coldRecovery], 100000, 12960⟩
  let opB : VaultOutput := ⟨2, 60000, [Party.owner, Party.oldAgent], [Party.coldRecovery], 100000, 12960⟩
  let chgB : VaultOutput := ⟨3, 29000, [Party.newAgent], [Party.coldRecovery], 100001, 12960⟩
  let appB : IssuedApproval := ⟨2, [Party.owner]⟩
  let s₀ : AuthorityState := ⟨[reserveR, opB], [Party.oldAgent], [appB], 100000, 0, 0⟩
  have hBefore : canAuthorizeOutput [Party.coldRecovery] [] 112958 reserveR = false := by
    have hDecF : decide (100000 + 12960 ≤ 112958 + 1) = false := decide_eq_false (by omega)
    unfold canAuthorizeOutput keysSatisfyOutput
    dsimp only [reserveR]
    rw [hDecF]
    decide
  have hAfter : canAuthorizeOutput [Party.coldRecovery] [] 112959 reserveR = true := by
    have hDecT : decide (100000 + 12960 ≤ 112959 + 1) = true := decide_eq_true (by omega)
    unfold canAuthorizeOutput keysSatisfyOutput
    dsimp only [reserveR]
    rw [hDecT]
    decide
  refine ⟨?_, hBefore, hAfter, ?_⟩
  · refine ⟨List.Mem.head _, ⟨Party.owner, List.Mem.head _, rfl⟩, ⟨Party.coldRecovery, List.Mem.head _, rfl⟩, ?_, ?_, rfl⟩
    · intro a ha
      simp only [List.mem_singleton] at ha
      subst ha
      decide
    · intro c hc
      simp only [List.mem_singleton] at hc
      subst hc
      rfl
  · let s₁ : AuthorityState := { s₀ with utxos := [reserveR, chgB], extractedSats := 0 + 31000 }
    let s₂ : AuthorityState := { s₁ with coalition := [Party.newAgent, Party.oldAgent], handoverCount := 0 + 1 }
    let s₃ : AuthorityState := { s₂ with utxos := [reserveR], extractedSats := (0 + 31000) + 29000 }
    let s₄ : AuthorityState := { s₃ with currentHeight := 100000 + 25920 }
    refine ⟨s₄, ?_, List.Mem.head _, by show (0 + 31000) + 29000 = 60000; omega, rfl, by show 100000 + 25920 = 125920; omega⟩
    have hKey1 : keysSatisfyOutput (s₀.coalition ++ appB.signers) s₀.currentHeight opB = true :=
      keysSatisfy_of_normal (by decide)
    have hAuth1 : canAuthorizeOutput s₀.coalition s₀.approvals s₀.currentHeight opB = true := by
      unfold canAuthorizeOutput
      dsimp only [s₀, appB, opB, List.any]
      rw [show (2 == 2) = true from rfl, Bool.true_and, hKey1]
      simp
    have hCons1 : 31000 + utxoValueSum [chgB] ≤ opB.valueSats := by
      dsimp only [utxoValueSum, chgB, opB]
      omega
    have hStep1 : AuthorityStep s₀ s₁ :=
      AuthorityStep.settleAuthorizedSpend s₀ [reserveR] [] opB [chgB] 31000 rfl hAuth1 hCons1
    have hStep2 : AuthorityStep s₁ s₂ :=
      AuthorityStep.agentHandover s₁
    have hKey3 : keysSatisfyOutput s₂.coalition s₂.currentHeight chgB = true :=
      keysSatisfy_of_normal (by decide)
    have hAuth3 : canAuthorizeOutput s₂.coalition s₂.approvals s₂.currentHeight chgB = true := by
      unfold canAuthorizeOutput
      rw [hKey3]
      rfl
    have hCons3 : 29000 + utxoValueSum [] ≤ chgB.valueSats := by
      dsimp only [utxoValueSum, chgB]
      omega
    have hStep3 : AuthorityStep s₂ s₃ :=
      AuthorityStep.settleAuthorizedSpend s₂ [reserveR] [] chgB [] 29000 rfl hAuth3 hCons3
    have hStep4 : AuthorityStep s₃ s₄ :=
      AuthorityStep.advanceBlocks s₃ 25920
    exact AuthorityReachable.step
      (AuthorityReachable.step
        (AuthorityReachable.step (AuthorityReachable.step (AuthorityReachable.refl s₀) hStep1) hStep2)
        hStep3)
      hStep4

/-- Distinguishing negative control (`aegis/verification.md` §V4 & `aegis/threat-model.md` Shared witness). -/
theorem v4_shared_funding_counterexample :
    let reserveCold : VaultOutput := ⟨0, 920000, [Party.owner], [Party.coldRecovery], 100000, 12960⟩
    let sharedSlice : VaultOutput := ⟨1, 20000, [Party.owner, Party.oldAgent], [Party.coldRecovery], 100000, 12960⟩
    let opB : VaultOutput := ⟨2, 60000, [Party.owner, Party.newAgent], [Party.coldRecovery], 100000, 12960⟩
    let sShared : AuthorityState :=
      ⟨[reserveCold, sharedSlice, opB], [Party.oldAgent], [⟨1, [Party.owner]⟩, ⟨2, [Party.owner]⟩], 100000, 0, 0⟩
    utxoValueSum sShared.utxos = 1000000 ∧
    ∃ sBreach : AuthorityState,
      AuthorityReachable sShared sBreach ∧
      sBreach.extractedSats = 80000 ∧
      60000 < sBreach.extractedSats := by
  dsimp only
  let reserveCold : VaultOutput := ⟨0, 920000, [Party.owner], [Party.coldRecovery], 100000, 12960⟩
  let sharedSlice : VaultOutput := ⟨1, 20000, [Party.owner, Party.oldAgent], [Party.coldRecovery], 100000, 12960⟩
  let opB : VaultOutput := ⟨2, 60000, [Party.owner, Party.newAgent], [Party.coldRecovery], 100000, 12960⟩
  let app1 : IssuedApproval := ⟨1, [Party.owner]⟩
  let app2 : IssuedApproval := ⟨2, [Party.owner]⟩
  let s₀ : AuthorityState :=
    ⟨[reserveCold, sharedSlice, opB], [Party.oldAgent], [app1, app2], 100000, 0, 0⟩
  have hInitSum : utxoValueSum s₀.utxos = 1000000 := by
    show 920000 + (20000 + (60000 + 0)) = 1000000
    omega
  refine ⟨hInitSum, ?_⟩
  let s₁ : AuthorityState := { s₀ with utxos := [reserveCold, opB], extractedSats := 0 + 20000 }
  let s₂ : AuthorityState := { s₁ with coalition := [Party.newAgent, Party.oldAgent], handoverCount := 0 + 1 }
  let s₃ : AuthorityState := { s₂ with utxos := [reserveCold], extractedSats := (0 + 20000) + 60000 }
  refine ⟨s₃, ?_, by show (0 + 20000) + 60000 = 80000; omega, by show 60000 < (0 + 20000) + 60000; omega⟩
  have hKey1 : keysSatisfyOutput (s₀.coalition ++ app1.signers) s₀.currentHeight sharedSlice = true :=
    keysSatisfy_of_normal (by decide)
  have hAuth1 : canAuthorizeOutput s₀.coalition s₀.approvals s₀.currentHeight sharedSlice = true := by
    unfold canAuthorizeOutput
    dsimp only [s₀, app1, app2, sharedSlice, List.any]
    rw [show (1 == 1) = true from rfl, Bool.true_and, hKey1]
    decide
  have hCons1 : 20000 + utxoValueSum [] ≤ sharedSlice.valueSats := by
    show 20000 + 0 ≤ 20000
    omega
  have h1 : AuthorityStep s₀ s₁ :=
    AuthorityStep.settleAuthorizedSpend s₀ [reserveCold] [opB] sharedSlice [] 20000 rfl hAuth1 hCons1
  have h2 : AuthorityStep s₁ s₂ :=
    AuthorityStep.agentHandover s₁
  have hKey3 : keysSatisfyOutput (s₂.coalition ++ app2.signers) s₂.currentHeight opB = true :=
    keysSatisfy_of_normal (by decide)
  have hAuth3 : canAuthorizeOutput s₂.coalition s₂.approvals s₂.currentHeight opB = true := by
    unfold canAuthorizeOutput
    dsimp only [s₂, s₁, s₀, app1, app2, opB, List.any]
    rw [show (1 == 2) = false from rfl, Bool.false_and, Bool.false_or, show (2 == 2) = true from rfl, Bool.true_and, hKey3]
    decide
  have hCons3 : 60000 + utxoValueSum [] ≤ opB.valueSats := by
    show 60000 + 0 ≤ 60000
    omega
  have h3 : AuthorityStep s₂ s₃ :=
    AuthorityStep.settleAuthorizedSpend s₂ [reserveCold] [] opB [] 60000 rfl hAuth3 hCons3
  exact AuthorityReachable.step
    (AuthorityReachable.step (AuthorityReachable.step (AuthorityReachable.refl s₀) h1) h2)
    h3

end Aegis
