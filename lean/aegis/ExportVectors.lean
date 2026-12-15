import Aegis

open Aegis

def verdictStr : Verdict → String
  | Verdict.matchOk => "MATCH"
  | Verdict.reject => "REJECT"
  | Verdict.unknown => "UNKNOWN"

def boolStr : Bool → String
  | true => "true"
  | false => "false"

def optNatJson : Option Nat → String
  | some n => toString n
  | none => "null"

def polDefault : Policy := ⟨60000, 940000, 1000, [0]⟩
def candP : Order := ⟨10, 2, [], 60000, 29000⟩
def orderOA : Order := ⟨11, 1, [], 40000, 0⟩
def orderOB : Order := ⟨12, 2, [], 60000, 20000⟩

def baseCtx : EvalContext := {
  inProfile := true, minimalEncoding := true, prevoutVerified := true, prevoutConsistent := true,
  recipientMatches := true, changeScriptMatches := true, changeControlKnown := true,
  feeKnown := true, feeSats := 1000, inventoryComplete := true, withinOrderCap := true,
  snapshotBalance := 1000000, settledPaid := 0, candidate := candP, liveOrders := [orderOB]
}

def exact15Live : List Order :=
  (List.range 15).map (fun i => ⟨100 + i, 10 + (i % 3), [], 1000 + i, 0⟩)

def oversizedLive16 : List Order :=
  (List.range 16).map (fun i => ⟨100 + i, 100 + i, [], 1000, 0⟩)

def trialCases : List (String × Policy × EvalContext) := [
  ("case_A_disjoint_breach", polDefault, { baseCtx with liveOrders := [orderOA] }),
  ("case_B_competing_match", polDefault, baseCtx),
  ("case_C_missing_inventory", polDefault, { baseCtx with liveOrders := [], inventoryComplete := false }),
  ("case_D_unapproved_change", polDefault, { baseCtx with changeScriptMatches := false, candidate := ⟨10, 2, [], 60000, 0⟩ }),
  ("case_E_fee_1001", polDefault, { baseCtx with feeSats := 1001, candidate := ⟨10, 2, [], 60000, 28999⟩ }),
  ("case_F_missing_prevout", polDefault, { baseCtx with prevoutVerified := false, feeKnown := false }),
  ("case_G_equality_40000", { polDefault with budget := 40000 }, baseCtx),
  ("case_G_below_39999", { polDefault with budget := 39999 }, baseCtx),
  ("case_H_out_of_profile", polDefault, { baseCtx with inProfile := false }),
  ("case_I_change_mismatch_missing_inv", polDefault, { baseCtx with changeScriptMatches := false, inventoryComplete := false, candidate := ⟨10, 2, [], 60000, 0⟩ }),
  ("case_K_candidate_only", polDefault, { baseCtx with liveOrders := [] }),
  ("case_L_protected_reserve_R", polDefault, { baseCtx with liveOrders := [], candidate := ⟨10, 0, [], 900000, 869000⟩ }),
  ("case_M_settled_prior_order", polDefault, { baseCtx with liveOrders := [], settledPaid := 40000, snapshotBalance := 960000 }),
  ("case_N_former_agent_change", polDefault, { baseCtx with liveOrders := [⟨12, 2, [], 60000, 0⟩] }),
  ("case_N_unknown_change_control", polDefault, { baseCtx with changeControlKnown := false }),
  ("case_O_conflicting_order_id", polDefault, { baseCtx with liveOrders := [⟨10, 2, [], 60000, 20000⟩] }),
  ("case_P_identical_duplicate_copies", polDefault, { baseCtx with liveOrders := [orderOB, orderOB, orderOB] }),
  ("case_Q_oversized_17_orders_cap_false", polDefault, { baseCtx with withinOrderCap := false, liveOrders := oversizedLive16 }),
  ("case_R_candidate_change_exceeds_inputs", polDefault, { baseCtx with candidate := ⟨10, 2, [], 60000, 60001⟩ }),
  ("case_S_live_order_duplicate_inputs", polDefault, { baseCtx with liveOrders := [⟨11, 1, [1], 40000, 0⟩] }),
  ("case_T_live_order_change_exceeds_inputs", polDefault, { baseCtx with liveOrders := [⟨11, 1, [], 40000, 40001⟩] }),
  ("case_U_settled_breach_oversized_inventory", { polDefault with budget := 39999 }, { baseCtx with settledPaid := 40000, withinOrderCap := false, liveOrders := oversizedLive16 }),
  ("case_V_exact_16_distinct_orders_match", polDefault, { baseCtx with liveOrders := exact15Live })
]

def orderToJson (o : Order) : String :=
  let inputs := String.intercalate ", " ((orderInputs o).map toString)
  let debStr := if orderWellFormed o then toString (orderDebit o) else "null"
  s!"\{\"order_id\": {o.orderId}, \"inputs\": [{inputs}], \"verified_input_sum\": {o.verifiedInputSum}, \"matched_owner_change\": {o.matchedOwnerChange}, \"debit\": {debStr}}"

def caseToJson (entry : String × Policy × EvalContext) : String :=
  let (label, pol, ctx) := entry
  let v := decideProposal pol ctx
  let rep := reportAmounts ctx
  let liveJson := String.intercalate ", " (ctx.liveOrders.map orderToJson)
  let protJson := String.intercalate ", " (pol.protectedOutpoints.map toString)
  s!"    \{\"label\": \"{label}\", \"budget\": {pol.budget}, \"reserve_floor\": {pol.reserveFloor}, \"fee_cap\": {pol.feeCap}, \"protected_outpoints\": [{protJson}], \"in_profile\": {boolStr ctx.inProfile}, \"minimal_encoding\": {boolStr ctx.minimalEncoding}, \"prevout_verified\": {boolStr ctx.prevoutVerified}, \"prevout_consistent\": {boolStr ctx.prevoutConsistent}, \"recipient_matches\": {boolStr ctx.recipientMatches}, \"change_script_matches\": {boolStr ctx.changeScriptMatches}, \"change_control_known\": {boolStr ctx.changeControlKnown}, \"fee_known\": {boolStr ctx.feeKnown}, \"fee_sats\": {ctx.feeSats}, \"inventory_complete\": {boolStr ctx.inventoryComplete}, \"within_order_cap\": {boolStr ctx.withinOrderCap}, \"snapshot_balance\": {ctx.snapshotBalance}, \"settled_paid\": {ctx.settledPaid}, \"candidate\": {orderToJson ctx.candidate}, \"live_orders\": [{liveJson}], \"candidate_debit\": {optNatJson rep.candidateDebit}, \"before\": {optNatJson rep.before}, \"if_authorized\": {optNatJson rep.ifAuthorized}, \"further_if_confirmed\": {optNatJson rep.furtherIfConfirmed}, \"minimum_retained\": {optNatJson rep.minimumRetained}, \"verdict\": \"{verdictStr v}\"}"

def firewallSamples : List (String × Nat × Nat × Nat × Nat × Nat × String × PayloadClassification) := [
  ("binance_eip7702_0x05_delegation", 100, 2, 2, 1000, 1000, "EIP7702_0x05", PayloadClassification.eip7702Delegation0x05),
  ("bybit_wasabi_delegatecall_upgrade", 100, 2, 2, 1000, 1000, "DELEGATECALL_WRITE", PayloadClassification.delegatecallStorageWrite),
  ("drift_unbounded_durable_nonce", 100, 2, 2, 1000, 1000, "UNBOUNDED_DURABLE_NONCE", PayloadClassification.unboundedDurableNonce),
  ("gnosis_pay_reverting_erc1271", 100, 2, 2, 1000, 1000, "REVERTING_ERC1271", PayloadClassification.revertingErc1271Staticcall),
  ("liquid_apechain_unbacked_mint", 100, 2, 2, 4000, 1000, "BOUNDED_TRANSFER:200", PayloadClassification.boundedValueTransfer 200),
  ("kelp_single_client_snapshot", 100, 1, 2, 1000, 1000, "BOUNDED_TRANSFER:200", PayloadClassification.boundedValueTransfer 200),
  ("single_client_configured_min_one", 100, 1, 1, 1000, 1000, "BOUNDED_TRANSFER:200", PayloadClassification.boundedValueTransfer 200),
  ("expired_offchain_grant", 201, 2, 2, 1000, 1000, "BOUNDED_TRANSFER:200", PayloadClassification.boundedValueTransfer 200),
  ("valid_maxima_bounded_transfer", 100, 2, 2, 1000, 1000, "BOUNDED_TRANSFER:200", PayloadClassification.boundedValueTransfer 200)
]

def fwToJson (entry : String × Nat × Nat × Nat × Nat × Nat × String × PayloadClassification) : String :=
  let (label, curH, clients, minC, minted, backed, tagStr, tag) := entry
  let v := evaluateAuthorityFirewall curH clients minC minted backed tag
  s!"    \{\"label\": \"{label}\", \"current_height\": {curH}, \"verified_clients\": {clients}, \"min_required_clients\": {minC}, \"total_minted\": {minted}, \"locked_backing\": {backed}, \"payload_tag\": \"{tagStr}\", \"verdict\": \"{verdictStr v}\"}"

def bip68Samples : List (String × Nat × Nat × Nat) := [
  ("original_at_tip_112958", 100000, 12960, 112958),
  ("original_at_tip_112959", 100000, 12960, 112959),
  ("later_deposit_at_tip_112959", 108000, 12960, 112959),
  ("later_deposit_at_outage_125920", 108000, 12960, 125920)
]

def bip68ToJson (entry : String × Nat × Nat × Nat) : String :=
  let (label, confH, delay, tipH) := entry
  let ok := bip68NextBlockEligible confH delay tipH
  s!"    \{\"label\": \"{label}\", \"confirm_height\": {confH}, \"delay_blocks\": {delay}, \"tip_height\": {tipH}, \"next_block_eligible\": {boolStr ok}}"

def main : IO Unit := do
  let caseLines := String.intercalate ",\n" (trialCases.map caseToJson)
  let fwLines := String.intercalate ",\n" (firewallSamples.map fwToJson)
  let bipLines := String.intercalate ",\n" (bip68Samples.map bip68ToJson)
  let json := String.intercalate "\n" [
    "{",
    "  \"schema_version\": \"1.1.0\",",
    "  \"generated_by\": \"lean/aegis (lake exe export-vectors)\",",
    "  \"trial_decision_vectors\": [",
    caseLines,
    "  ],",
    "  \"authority_firewall_vectors\": [",
    fwLines,
    "  ],",
    "  \"bip68_recovery_vectors\": [",
    bipLines,
    "  ]",
    "}"
  ]
  IO.println json
