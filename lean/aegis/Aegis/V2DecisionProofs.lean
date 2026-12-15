import Aegis.V2DecisionSpec
import Aegis.V1AccountingProofs

namespace Aegis

theorem v2_match_soundness : V2MatchSoundnessStmt := by
  intro pol ctx hDec
  unfold decideProposal at hDec
  dsimp only at hDec
  by_cases hCan : (orderWellFormed ctx.candidate && searchEligible ctx.candidate ctx.liveOrders) = true
  · simp only [hCan, ite_true, Bool.not_true, Bool.or_false] at hDec
    have hCanSplit : orderWellFormed ctx.candidate = true ∧ searchEligible ctx.candidate ctx.liveOrders = true := by
      simpa [Bool.and_eq_true] using hCan
    simp only [hCanSplit.1, Bool.not_true, Bool.or_false] at hDec
    split at hDec
    · contradiction
    · rename_i hNoReject
      split at hDec
      · contradiction
      · rename_i hNoUnknown
        simp only [Bool.or_eq_true, Bool.not_eq_true', Bool.and_eq_true, decide_eq_true_eq,
          not_or, Bool.not_eq_false, Bool.not_eq_true] at hNoReject hNoUnknown
        obtain ⟨⟨⟨⟨⟨⟨⟨hMin, hPrevCons⟩, hRec⟩, hChg⟩, hFeeNot⟩, hProt⟩, hBudNot⟩, hFloorNot⟩ := hNoReject
        obtain ⟨⟨⟨⟨⟨hProf, hPrevVer⟩, hFeeKn⟩, hChgCtrl⟩, hInv⟩, hCap⟩ := hNoUnknown
        have hElig :
            ctx.liveOrders.all orderWellFormed = true ∧
            hasOrderIdConflict (ctx.candidate :: ctx.liveOrders) = false ∧
            (dedupIdentical (ctx.candidate :: ctx.liveOrders)).length ≤ 16 := by
          have hs := hCanSplit.2
          unfold searchEligible at hs
          dsimp only at hs
          simp only [Bool.and_eq_true, Bool.not_eq_true', decide_eq_true_eq] at hs
          exact ⟨hs.1.1, hs.1.2, hs.2⟩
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
          hCanSplit.1, hElig.1, hElig.2.1, hElig.2.2, hFeeLe, hProt, hBudLe, hFloorLe⟩
  · have hCF : (orderWellFormed ctx.candidate && searchEligible ctx.candidate ctx.liveOrders) = false :=
      Bool.eq_false_iff.mpr hCan
    simp only [hCF, Bool.false_eq_true, ite_false, Bool.not_false, Bool.or_true, ite_true] at hDec
    split at hDec <;> contradiction

theorem v2_violation_precedence : V2ViolationPrecedenceStmt := by
  intro pol ctx hViol
  unfold decideProposal
  dsimp only
  let eff :=
    if (orderWellFormed ctx.candidate && searchEligible ctx.candidate ctx.liveOrders) = true
    then maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders))
    else minKnownPending ctx
  have hCond :
      (!ctx.minimalEncoding || !ctx.prevoutConsistent || !ctx.recipientMatches ||
       !ctx.changeScriptMatches || !orderWellFormed ctx.candidate ||
       (ctx.feeKnown && decide (pol.feeCap < ctx.feeSats)) ||
       anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) ||
       decide (pol.budget < ctx.settledPaid + eff) ||
       (ctx.prevoutVerified && decide (ctx.snapshotBalance < pol.reserveFloor + eff))) = true := by
    rcases hViol with hChg | hRec | hMin | hPrev | hCandBad | ⟨hFeeKn, hFeeLt⟩ | hProt |
        hSettledLt | ⟨hPrevVer, hFloor0⟩ | ⟨hCandOk, hElig, hBud⟩ | ⟨hCandOk, hElig, hPrevVer, hFlr⟩
    · simp [hChg]
    · simp [hRec]
    · simp [hMin]
    · simp [hPrev]
    · simp [hCandBad]
    · simp [hFeeKn, decide_eq_true hFeeLt]
    · simp [hProt]
    · have hEffLt : pol.budget < ctx.settledPaid + eff :=
        Nat.lt_of_lt_of_le hSettledLt (Nat.le_add_right _ _)
      simp [decide_eq_true hEffLt]
    · have hFlrLt : ctx.snapshotBalance < pol.reserveFloor + eff :=
        Nat.lt_of_lt_of_le hFloor0 (Nat.le_add_right _ _)
      simp [hPrevVer, decide_eq_true hFlrLt]
    · have hCan : (orderWellFormed ctx.candidate && searchEligible ctx.candidate ctx.liveOrders) = true := by
        simp [hCandOk, hElig]
      have hEffEq : eff = maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) := by
        dsimp [eff]; rw [ite_eq_left hCan]
      rw [hEffEq]
      simp [decide_eq_true hBud]
    · have hCan : (orderWellFormed ctx.candidate && searchEligible ctx.candidate ctx.liveOrders) = true := by
        simp [hCandOk, hElig]
      have hEffEq : eff = maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) := by
        dsimp [eff]; rw [ite_eq_left hCan]
      rw [hEffEq]
      simp [hPrevVer, decide_eq_true hFlr]
  dsimp [eff] at hCond
  rw [ite_eq_left hCond]

/-- Anti-vacuity distinguishing controls across trial Cases A-N, malformed records, oversized caps, and BIP 68 (`aegis/trial.md`). -/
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
    let fifteenLive : List Order := (List.range 15).map (fun i => ⟨100 + i, 10 + (i % 3), [], 1000 + i, 0⟩)
    let sixteenLive : List Order := (List.range 16).map (fun i => ⟨100 + i, 100 + i, [], 1000, 0⟩)
    -- Case A: REJECT; Case B: MATCH; Case C: UNKNOWN with candidateDebit = some 31000 & before = none
    decideProposal pol { baseB with liveOrders := [orderOA] } = Verdict.reject ∧
    decideProposal pol baseB = Verdict.matchOk ∧
    decideProposal pol { baseB with liveOrders := [], inventoryComplete := false } = Verdict.unknown ∧
    (reportAmounts { baseB with liveOrders := [], inventoryComplete := false }).candidateDebit = some 31000 ∧
    (reportAmounts { baseB with liveOrders := [], inventoryComplete := false }).before = none ∧
    -- Case D (unapproved change script, debit 60,000): REJECT; Case E (fee 1,001): REJECT
    decideProposal pol { baseB with changeScriptMatches := false, candidate := ⟨10, 2, [], 60000, 0⟩ } = Verdict.reject ∧
    decideProposal pol { baseB with feeSats := 1001, candidate := ⟨10, 2, [], 60000, 28999⟩ } = Verdict.reject ∧
    -- Case F (missing B value): UNKNOWN; Case G (40,000 MATCH vs 39,999 REJECT)
    decideProposal pol { baseB with prevoutVerified := false, feeKnown := false } = Verdict.unknown ∧
    decideProposal { pol with budget := 40000 } baseB = Verdict.matchOk ∧
    decideProposal { pol with budget := 39999 } baseB = Verdict.reject ∧
    -- Case H (out-of-profile PSBT field): UNKNOWN; Case I (D + missing inventory): REJECT + candidateDebit = 60,000 + before = none
    decideProposal pol { baseB with inProfile := false } = Verdict.unknown ∧
    decideProposal pol { baseB with changeScriptMatches := false, inventoryComplete := false, candidate := ⟨10, 2, [], 60000, 0⟩ } = Verdict.reject ∧
    (reportAmounts { baseB with changeScriptMatches := false, inventoryComplete := false, candidate := ⟨10, 2, [], 60000, 0⟩ }).candidateDebit = some 60000 ∧
    (reportAmounts { baseB with changeScriptMatches := false, inventoryComplete := false, candidate := ⟨10, 2, [], 60000, 0⟩ }).ifAuthorized = none ∧
    -- Case K (P alone): MATCH; Case L (consumes protected R=0): REJECT; Case M (settled O=40,000): REJECT
    decideProposal pol { baseB with liveOrders := [] } = Verdict.matchOk ∧
    decideProposal pol { baseB with liveOrders := [], candidate := ⟨10, 0, [], 900000, 869000⟩ } = Verdict.reject ∧
    decideProposal pol { baseB with liveOrders := [], settledPaid := 40000, snapshotBalance := 960000 } = Verdict.reject ∧
    -- Case N (former-agent change -> 60,000 MATCH at equality; missing control -> UNKNOWN with null joint bounds)
    decideProposal pol { baseB with liveOrders := [⟨12, 2, [], 60000, 0⟩] } = Verdict.matchOk ∧
    decideProposal pol { baseB with changeControlKnown := false } = Verdict.unknown ∧
    (reportAmounts { baseB with changeControlKnown := false }).ifAuthorized = none ∧
    -- Conflicting orderId -> UNKNOWN; identical copies -> MATCH; exact-16 -> MATCH; 17 -> UNKNOWN
    decideProposal pol { baseB with liveOrders := [⟨10, 2, [], 60000, 20000⟩] } = Verdict.unknown ∧
    decideProposal pol { baseB with liveOrders := [orderOB, orderOB, orderOB] } = Verdict.matchOk ∧
    decideProposal pol { baseB with liveOrders := fifteenLive } = Verdict.matchOk ∧
    decideProposal pol { baseB with withinOrderCap := false, liveOrders := sixteenLive } = Verdict.unknown ∧
    -- Malformed candidate change > input -> REJECT; malformed live duplicate inputs or change > input -> UNKNOWN
    decideProposal pol { baseB with candidate := ⟨10, 2, [], 60000, 60001⟩ } = Verdict.reject ∧
    decideProposal pol { baseB with liveOrders := [⟨11, 1, [1], 40000, 0⟩] } = Verdict.unknown ∧
    decideProposal pol { baseB with liveOrders := [⟨11, 1, [], 40000, 40001⟩] } = Verdict.unknown ∧
    -- Settled budget breach preserved even when oversized (>16)
    decideProposal { pol with budget := 39999 } { baseB with settledPaid := 40000, withinOrderCap := false, liveOrders := sixteenLive } = Verdict.reject ∧
    -- BIP 68 height boundaries (100,000 + 12,960 = 112,960; 108,000 + 12,960 = 120,960)
    bip68NextBlockEligible 100000 12960 112958 = false ∧
    bip68NextBlockEligible 100000 12960 112959 = true ∧
    bip68NextBlockEligible 108000 12960 112959 = false ∧
    bip68NextBlockEligible 108000 12960 125920 = true := by
  decide

end Aegis
