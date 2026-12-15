import Aegis.V1AccountingSpec

namespace Aegis

/-- Tri-state scoped decision (`aegis/README.md` §4). -/
inductive Verdict where
  | matchOk
  | reject
  | unknown
  deriving Repr, DecidableEq

/-- Separately obtained owner policy constraints. -/
structure Policy where
  budget : Nat
  reserveFloor : Nat
  feeCap : Nat
  protectedOutpoints : List Nat
  deriving Repr, DecidableEq

/-- Evidence bundle for evaluating one candidate PSBT against live inventory and snapshot state. -/
structure EvalContext where
  inProfile : Bool
  minimalEncoding : Bool
  prevoutVerified : Bool
  prevoutConsistent : Bool
  recipientMatches : Bool
  changeScriptMatches : Bool
  changeControlKnown : Bool
  feeKnown : Bool
  feeSats : Nat
  inventoryComplete : Bool
  withinOrderCap : Bool
  snapshotBalance : Nat
  settledPaid : Nat
  candidate : Order
  liveOrders : List Order
  deriving Repr, DecidableEq

/-- True iff any input of `o` touches a protected reserve outpoint. -/
def orderTouchesProtected (protectedIds : List Nat) (o : Order) : Bool :=
  (orderInputs o).any (fun i => protectedIds.elem i)

/-- True iff the candidate or any live order touches a protected reserve outpoint. -/
def anyTouchesProtected (protectedIds : List Nat) (orders : List Order) : Bool :=
  orders.any (orderTouchesProtected protectedIds)

/-- BIP 68 block-based relative lock eligibility for the next candidate block (`tipHeight + 1 >= confirmHeight + delay`). -/
def bip68NextBlockEligible (confirmHeight delayBlocks tipHeight : Nat) : Bool :=
  decide (confirmHeight + delayBlocks ≤ tipHeight + 1)

/-- Deterministic fail-closed V2 decision rule: definite violations (`REJECT`) take precedence over missing evidence (`UNKNOWN`). -/
def decideProposal (pol : Policy) (ctx : EvalContext) : Verdict :=
  let candInputsClean := noDup (orderInputs ctx.candidate)
  let feeViolation := ctx.feeKnown && decide (pol.feeCap < ctx.feeSats)
  let protectedViolation := anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders)
  let maxPend := maxPending [] (ctx.candidate :: ctx.liveOrders)
  let knownBudgetViolation := decide (pol.budget < ctx.settledPaid + maxPend)
  let knownFloorViolation :=
    ctx.prevoutVerified && decide (ctx.snapshotBalance < pol.reserveFloor + maxPend)
  if !ctx.minimalEncoding || !ctx.prevoutConsistent || !ctx.recipientMatches ||
     !ctx.changeScriptMatches || !candInputsClean || feeViolation ||
     protectedViolation || knownBudgetViolation || knownFloorViolation then
    Verdict.reject
  else if !ctx.inProfile || !ctx.prevoutVerified || !ctx.feeKnown ||
          !ctx.changeControlKnown || !ctx.inventoryComplete || !ctx.withinOrderCap then
    Verdict.unknown
  else
    Verdict.matchOk

/-- Locked Obligation V2a (Soundness): `MATCH` implies complete evidence, clean inputs, fee compliance,
    protected-outpoint avoidance, and universal budget + reserve-floor preservation across all feasible subsets. -/
def V2MatchSoundnessStmt : Prop :=
  ∀ (pol : Policy) (ctx : EvalContext),
    decideProposal pol ctx = Verdict.matchOk →
    ctx.inProfile = true ∧
    ctx.minimalEncoding = true ∧
    ctx.prevoutVerified = true ∧
    ctx.prevoutConsistent = true ∧
    ctx.recipientMatches = true ∧
    ctx.changeScriptMatches = true ∧
    ctx.changeControlKnown = true ∧
    ctx.inventoryComplete = true ∧
    ctx.withinOrderCap = true ∧
    ctx.feeSats ≤ pol.feeCap ∧
    anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) = false ∧
    ctx.settledPaid + maxPending [] (ctx.candidate :: ctx.liveOrders) ≤ pol.budget ∧
    pol.reserveFloor + maxPending [] (ctx.candidate :: ctx.liveOrders) ≤ ctx.snapshotBalance

/-- Locked Obligation V2b (Violation Precedence): A known change-script, recipient, encoding, prevout,
    protected-outpoint, or lower-bound budget violation produces `REJECT` even when `inventoryComplete = false` (`Case I`). -/
def V2ViolationPrecedenceStmt : Prop :=
  ∀ (pol : Policy) (ctx : EvalContext),
    (ctx.changeScriptMatches = false ∨
     ctx.recipientMatches = false ∨
     ctx.minimalEncoding = false ∨
     ctx.prevoutConsistent = false ∨
     anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) = true ∨
     pol.budget < ctx.settledPaid + maxPending [] (ctx.candidate :: ctx.liveOrders)) →
    decideProposal pol ctx = Verdict.reject

end Aegis
