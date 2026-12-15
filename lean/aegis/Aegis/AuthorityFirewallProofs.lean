import Aegis.AuthorityFirewallSpec

namespace Aegis

theorem authority_firewall_soundness : AuthorityFirewallSoundnessStmt := by
  intro curH clients minClients minted backed payload
  unfold evaluateAuthorityFirewall
  constructor
  · intro hMatch
    by_cases hBack : backed < minted
    · simp [decide_eq_true hBack] at hMatch
    · simp only [decide_eq_false hBack, Bool.false_eq_true, ite_false] at hMatch
      have hBackLe : minted ≤ backed := Nat.le_of_not_lt hBack
      cases payload with
      | eip7702Delegation0x05 => contradiction
      | delegatecallStorageWrite => contradiction
      | unboundedDurableNonce => contradiction
      | revertingErc1271Staticcall => contradiction
      | unknownExtension => contradiction
      | boundedValueTransfer maxH =>
        dsimp only at hMatch
        by_cases hExp : maxH < curH
        · simp [decide_eq_true hExp] at hMatch
        · simp only [decide_eq_false hExp, Bool.false_eq_true, ite_false] at hMatch
          by_cases hCl : clients < minClients
          · simp [decide_eq_true hCl] at hMatch
          · by_cases hMin2 : minClients < 2
            · simp [decide_eq_true hMin2] at hMatch
            · exact ⟨hBackLe, Nat.le_of_not_lt hMin2, Nat.le_of_not_lt hCl, ⟨maxH, rfl, Nat.le_of_not_lt hExp⟩⟩
  · rintro ⟨hBackLe, hMinGe2, hClientsGe, ⟨maxH, rfl, hNotExp⟩⟩
    have hNotBack : ¬(backed < minted) := Nat.not_lt.mpr hBackLe
    have hNotMaxLt : ¬(maxH < curH) := Nat.not_lt.mpr hNotExp
    have hNotClLt : ¬(clients < minClients) := Nat.not_lt.mpr hClientsGe
    have hNotMin2 : ¬(minClients < 2) := Nat.not_lt.mpr hMinGe2
    simp [decide_eq_false hNotBack, decide_eq_false hNotMaxLt, decide_eq_false hNotClLt, decide_eq_false hNotMin2]

/-- Concrete 2025-2026 exploit-class firewall controls (including configured-min-1 refusal). -/
theorem authority_firewall_exploit_controls :
    evaluateAuthorityFirewall 100 2 2 1000 1000 PayloadClassification.eip7702Delegation0x05 = Verdict.reject ∧
    evaluateAuthorityFirewall 100 2 2 1000 1000 PayloadClassification.delegatecallStorageWrite = Verdict.reject ∧
    evaluateAuthorityFirewall 100 2 2 1000 1000 PayloadClassification.unboundedDurableNonce = Verdict.reject ∧
    evaluateAuthorityFirewall 100 2 2 1000 1000 PayloadClassification.revertingErc1271Staticcall = Verdict.reject ∧
    evaluateAuthorityFirewall 100 2 2 4000 1000 (PayloadClassification.boundedValueTransfer 200) = Verdict.reject ∧
    evaluateAuthorityFirewall 100 1 2 1000 1000 (PayloadClassification.boundedValueTransfer 200) = Verdict.unknown ∧
    evaluateAuthorityFirewall 100 1 1 1000 1000 (PayloadClassification.boundedValueTransfer 200) = Verdict.unknown ∧
    evaluateAuthorityFirewall 201 2 2 1000 1000 (PayloadClassification.boundedValueTransfer 200) = Verdict.reject ∧
    evaluateAuthorityFirewall 100 2 2 1000 1000 (PayloadClassification.boundedValueTransfer 200) = Verdict.matchOk := by
  decide

end Aegis
