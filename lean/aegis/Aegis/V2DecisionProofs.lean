import Aegis.V2DecisionSpec
import Aegis.V1AccountingProofs

namespace Aegis

theorem v2_match_soundness : V2MatchSoundnessStmt := by
  intro pol ctx hDec
  unfold decideProposal at hDec
  dsimp only at hDec
  by_cases hSearch : searchEligible ctx.candidate ctx.liveOrders = true
  · simp only [hSearch, ite_true, Bool.true_and, Bool.not_true, Bool.or_false] at hDec
    split at hDec
    · contradiction
    · rename_i hNoReject
      split at hDec
      · contradiction
      · rename_i hNoUnknown
        simp only [Bool.or_eq_true, Bool.not_eq_true', Bool.and_eq_true, decide_eq_true_eq,
          not_or, Bool.not_eq_false, Bool.not_eq_true] at hNoReject hNoUnknown
        obtain ⟨⟨⟨⟨⟨⟨⟨⟨hMin, hPrevCons⟩, hRec⟩, hChg⟩, _hCandClean⟩, hFeeNot⟩, hProt⟩, hBudNot⟩, hFloorNot⟩ := hNoReject
        obtain ⟨⟨⟨⟨⟨hProf, hPrevVer⟩, hFeeKn⟩, hChgCtrl⟩, hInv⟩, hCap⟩ := hNoUnknown
        have hSearchParts :
            hasOrderIdConflict (ctx.candidate :: ctx.liveOrders) = false ∧
            (dedupIdentical (ctx.candidate :: ctx.liveOrders)).length ≤ 16 := by
          unfold searchEligible at hSearch
          dsimp only at hSearch
          simp only [Bool.and_eq_true, Bool.not_eq_true', decide_eq_true_eq] at hSearch
          exact hSearch
        have hFeeLe : ctx.feeSats ≤ pol.feeCap := by
          by_cases hLt : pol.feeCap < ctx.feeSats
          · exfalso; exact hFeeNot ⟨hFeeKn, hLt⟩
          · exact Nat.le_of_not_lt hLt
        have hBudLe : ctx.settledPaid + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) ≤ pol.budget :=
          Nat.le_of_not_lt hBudNot
        have hFloorLe : pol.reserveFloor + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) ≤ ctx.snapshotBalance := by
          by_cases hLt : ctx.snapshotBalance < pol.reserveFloor + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders))
          · exfalso; exact hFloorNot ⟨hPrevVer, hLt⟩
          · exact Nat.le_of_not_lt hLt
        exact ⟨hProf, hMin, hPrevVer, hPrevCons, hRec, hChg, hChgCtrl, hInv, hCap,
          hSearchParts.1, hSearchParts.2, hFeeLe, hProt, hBudLe, hFloorLe⟩
  · have hSF : searchEligible ctx.candidate ctx.liveOrders = false := Bool.eq_false_iff.mpr hSearch
    simp only [hSF, Bool.false_eq_true, ite_false, Bool.false_and, Bool.or_false,
      Bool.not_false, Bool.or_true, ite_true] at hDec
    split at hDec <;> contradiction

theorem v2_violation_precedence : V2ViolationPrecedenceStmt := by
  intro pol ctx hViol
  unfold decideProposal
  dsimp only
  have hCond :
      (!ctx.minimalEncoding || !ctx.prevoutConsistent || !ctx.recipientMatches ||
       !ctx.changeScriptMatches || !noDup (orderInputs ctx.candidate) ||
       (ctx.feeKnown && decide (pol.feeCap < ctx.feeSats)) ||
       anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) ||
       (searchEligible ctx.candidate ctx.liveOrders &&
        decide (pol.budget < ctx.settledPaid +
          (if searchEligible ctx.candidate ctx.liveOrders = true
           then maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) else 0))) ||
       ((searchEligible ctx.candidate ctx.liveOrders && ctx.prevoutVerified) &&
        decide (ctx.snapshotBalance < pol.reserveFloor +
          (if searchEligible ctx.candidate ctx.liveOrders = true
           then maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) else 0)))) = true := by
    rcases hViol with hChg | hRec | hMin | hPrev | hProt | ⟨hSearch, hBud⟩
    · simp [hChg]
    · simp [hRec]
    · simp [hMin]
    · simp [hPrev]
    · simp [hProt]
    · simp [hSearch, decide_eq_true hBud]
  rw [ite_eq_left hCond]

/-- Anti-vacuity distinguishing controls across trial Cases A-N, orderId conflicts, oversized caps, and BIP 68 (`aegis/trial.md`). -/
theorem v2_trial_decision_controls :
    let pol : Policy := ⟨60000, 940000, 1000, [0]⟩
    let candP : Order := ⟨10, 2, [], 60000, 29000⟩
    let orderOA : Order := ⟨11, 1, [], 40000, 0⟩
    let orderOB : Order := ⟨12, 2, [], 60000, 20000⟩
    let baseB : EvalContext := {
      inProfile := true, minimalEncoding := true, prevoutVerified := true, prevoutConsistent := true,
      recipientMatches := true, changeScriptMatches := true, changeControlKnown := true,
      feeKnown := true, feeSats := 1000, inventoryComplete := true, withinOrderCap := true,
      snapshotBalance := 1000000, settledPaid := 0, candidate := candP, liveOrders := [orderOB]
    }
    let seventeenLive : List Order := (List.range 16).map (fun i => ⟨100 + i, 100 + i, [], 1000, 0⟩)
    -- Case A: REJECT; Case B: MATCH; Case C: UNKNOWN
    decideProposal pol { baseB with liveOrders := [orderOA] } = Verdict.reject ∧
    decideProposal pol baseB = Verdict.matchOk ∧
    decideProposal pol { baseB with liveOrders := [], inventoryComplete := false } = Verdict.unknown ∧
    -- Case D (unapproved change script, debit 60,000): REJECT; Case E (fee 1,001): REJECT
    decideProposal pol { baseB with changeScriptMatches := false, candidate := ⟨10, 2, [], 60000, 0⟩ } = Verdict.reject ∧
    decideProposal pol { baseB with feeSats := 1001, candidate := ⟨10, 2, [], 60000, 28999⟩ } = Verdict.reject ∧
    -- Case F (missing B value): UNKNOWN; Case G (40,000 MATCH vs 39,999 REJECT)
    decideProposal pol { baseB with prevoutVerified := false, feeKnown := false } = Verdict.unknown ∧
    decideProposal { pol with budget := 40000 } baseB = Verdict.matchOk ∧
    decideProposal { pol with budget := 39999 } baseB = Verdict.reject ∧
    -- Case H (out-of-profile PSBT field): UNKNOWN; Case I (D + missing inventory): REJECT precedence
    decideProposal pol { baseB with inProfile := false } = Verdict.unknown ∧
    decideProposal pol { baseB with changeScriptMatches := false, inventoryComplete := false, candidate := ⟨10, 2, [], 60000, 0⟩ } = Verdict.reject ∧
    -- Case K (P alone): MATCH; Case L (consumes protected R=0): REJECT; Case M (settled O=40,000): REJECT
    decideProposal pol { baseB with liveOrders := [] } = Verdict.matchOk ∧
    decideProposal pol { baseB with liveOrders := [], candidate := ⟨10, 0, [], 900000, 869000⟩ } = Verdict.reject ∧
    decideProposal pol { baseB with liveOrders := [], settledPaid := 40000, snapshotBalance := 960000 } = Verdict.reject ∧
    -- Case N (former-agent change -> 60,000 MATCH at equality; missing control -> UNKNOWN)
    decideProposal pol { baseB with liveOrders := [⟨12, 2, [], 60000, 0⟩] } = Verdict.matchOk ∧
    decideProposal pol { baseB with changeControlKnown := false } = Verdict.unknown ∧
    -- Conflicting orderId -> UNKNOWN; identical copies -> deduplicated MATCH; >16 distinct orders -> UNKNOWN
    decideProposal pol { baseB with liveOrders := [⟨10, 2, [], 60000, 20000⟩] } = Verdict.unknown ∧
    decideProposal pol { baseB with liveOrders := [orderOB, orderOB, orderOB] } = Verdict.matchOk ∧
    decideProposal pol { baseB with withinOrderCap := false, liveOrders := seventeenLive } = Verdict.unknown ∧
    -- BIP 68 height boundaries (100,000 + 12,960 = 112,960; 108,000 + 12,960 = 120,960)
    bip68NextBlockEligible 100000 12960 112958 = false ∧
    bip68NextBlockEligible 100000 12960 112959 = true ∧
    bip68NextBlockEligible 108000 12960 112959 = false ∧
    bip68NextBlockEligible 108000 12960 125920 = true := by
  decide

end Aegis
