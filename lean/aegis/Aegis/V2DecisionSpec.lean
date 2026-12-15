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

/-- Structured report quantities (`None` / `null` when evidence is incomplete or search is ineligible). -/
structure ReportAmounts where
  candidateDebit : Option Nat
  before : Option Nat
  ifAuthorized : Option Nat
  furtherIfConfirmed : Option Nat
  minimumRetained : Option Nat
  deriving Repr, DecidableEq

/-- Discard byte-identical duplicate `Order` records while preserving first-seen catalogue order (`aegis/README.md` §2). -/
def dedupIdentical : List Order → List Order
  | [] => []
  | o :: rest => o :: (dedupIdentical rest).filter (fun x => !(x == o))

/-- True iff two non-identical `Order` records share the same `orderId` (`aegis/README.md` §2). -/
def hasOrderIdConflict : List Order → Bool
  | [] => false
  | o :: rest =>
    rest.any (fun x => (x.orderId == o.orderId) && !(x == o)) || hasOrderIdConflict rest

/-- True iff all live orders are well-formed, no `orderId` conflicts exist, and `<= 16` distinct orders remain. -/
def searchEligible (candidate : Order) (liveOrders : List Order) : Bool :=
  let raw := candidate :: liveOrders
  liveOrders.all orderWellFormed &&
  !(hasOrderIdConflict raw) &&
  decide ((dedupIdentical raw).length ≤ 16)

/-- Sound `O(1)` lower bound on pending debit (`0` from `∅`, or `orderDebit candidate` when candidate inputs/amounts are verified). -/
def minKnownPending (ctx : EvalContext) : Nat :=
  if ctx.prevoutVerified && orderWellFormed ctx.candidate then
    orderDebit ctx.candidate
  else
    0

/-- Honest report fields (`aegis/trial.md` Cases C, F, I, N): withholds joint bounds (`none`) whenever
    inventory/prevouts/change-control are incomplete or search is ineligible, while still reporting known `candidateDebit`. -/
def reportAmounts (ctx : EvalContext) : ReportAmounts :=
  let candDeb :=
    if ctx.prevoutVerified && orderWellFormed ctx.candidate then
      some (orderDebit ctx.candidate)
    else
      none
  let canSearch := searchEligible ctx.candidate ctx.liveOrders
  let boundsKnown :=
    orderWellFormed ctx.candidate &&
    ctx.prevoutVerified &&
    ctx.changeControlKnown &&
    ctx.inventoryComplete &&
    ctx.withinOrderCap &&
    canSearch
  if boundsKnown then
    let dedupLive := dedupIdentical ctx.liveOrders
    let dedupComb := dedupIdentical (ctx.candidate :: ctx.liveOrders)
    let maxLive := maxPending [] dedupLive
    let maxComb := maxPending [] dedupComb
    let further := maxPending (orderInputs ctx.candidate) dedupLive
    {
      candidateDebit := candDeb
      before := some (ctx.settledPaid + maxLive)
      ifAuthorized := some (ctx.settledPaid + maxComb)
      furtherIfConfirmed := some further
      minimumRetained := some (ctx.snapshotBalance - maxComb)
    }
  else
    {
      candidateDebit := candDeb
      before := none
      ifAuthorized := none
      furtherIfConfirmed := none
      minimumRetained := none
    }

/-- True iff any input of `o` touches a protected reserve outpoint. -/
def orderTouchesProtected (protectedIds : List Nat) (o : Order) : Bool :=
  (orderInputs o).any (fun i => protectedIds.elem i)

/-- True iff the candidate or any live order touches a protected reserve outpoint. -/
def anyTouchesProtected (protectedIds : List Nat) (orders : List Order) : Bool :=
  orders.any (orderTouchesProtected protectedIds)

/-- BIP 68 block-based relative lock eligibility for the next candidate block (`tipHeight + 1 >= confirmHeight + delay`). -/
def bip68NextBlockEligible (confirmHeight delayBlocks tipHeight : Nat) : Bool :=
  decide (confirmHeight + delayBlocks ≤ tipHeight + 1)

/-- Deterministic fail-closed V2 decision rule:
    - Malformed candidate (`!orderWellFormed ctx.candidate`) or any definite violation (`REJECT`) takes precedence.
    - Preserves `O(1)` settled and candidate lower-bound budget/floor breaches even when subset search is unavailable.
    - Malformed live orders, conflicting `orderId` records, or `> 16` distinct orders short-circuit to `UNKNOWN`. -/
def decideProposal (pol : Policy) (ctx : EvalContext) : Verdict :=
  let raw := ctx.candidate :: ctx.liveOrders
  let dedupComb := dedupIdentical raw
  let candValid := orderWellFormed ctx.candidate
  let canSearch := candValid && searchEligible ctx.candidate ctx.liveOrders
  let feeViolation := ctx.feeKnown && decide (pol.feeCap < ctx.feeSats)
  let protectedViolation := anyTouchesProtected pol.protectedOutpoints raw
  let effectivePend := if canSearch then maxPending [] dedupComb else minKnownPending ctx
  let knownBudgetViolation := decide (pol.budget < ctx.settledPaid + effectivePend)
  let knownFloorViolation :=
    ctx.prevoutVerified && decide (ctx.snapshotBalance < pol.reserveFloor + effectivePend)
  if !ctx.minimalEncoding || !ctx.prevoutConsistent || !ctx.recipientMatches ||
     !ctx.changeScriptMatches || !candValid || feeViolation ||
     protectedViolation || knownBudgetViolation || knownFloorViolation then
    Verdict.reject
  else if !ctx.inProfile || !ctx.prevoutVerified || !ctx.feeKnown ||
          !ctx.changeControlKnown || !ctx.inventoryComplete || !ctx.withinOrderCap ||
          !canSearch then
    Verdict.unknown
  else
    Verdict.matchOk

/-- Locked Obligation V2a (Soundness): `MATCH` implies complete evidence, well-formed candidate and live orders,
    unique order IDs, `<= 16` distinct orders, fee compliance, protected-outpoint avoidance, and universal
    budget + reserve-floor preservation across all feasible subsets. -/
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
    orderWellFormed ctx.candidate = true ∧
    ctx.liveOrders.all orderWellFormed = true ∧
    hasOrderIdConflict (ctx.candidate :: ctx.liveOrders) = false ∧
    (dedupIdentical (ctx.candidate :: ctx.liveOrders)).length ≤ 16 ∧
    ctx.feeSats ≤ pol.feeCap ∧
    anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) = false ∧
    ctx.settledPaid + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) ≤ pol.budget ∧
    pol.reserveFloor + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) ≤ ctx.snapshotBalance

/-- Locked Obligation V2b (Violation Precedence): Every established violation — encoding, prevout, recipient,
    change-script, malformed candidate, fee cap, protected outpoint, `O(1)` settled/candidate lower-bound
    budget or floor breach, or search-eligible joint budget/floor breach — produces `REJECT` even when
    unrelated evidence is missing (`inventoryComplete = false`, oversized, or conflicted). -/
def V2ViolationPrecedenceStmt : Prop :=
  ∀ (pol : Policy) (ctx : EvalContext),
    (ctx.changeScriptMatches = false ∨
     ctx.recipientMatches = false ∨
     ctx.minimalEncoding = false ∨
     ctx.prevoutConsistent = false ∨
     orderWellFormed ctx.candidate = false ∨
     (ctx.feeKnown = true ∧ pol.feeCap < ctx.feeSats) ∨
     anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) = true ∨
     pol.budget < ctx.settledPaid ∨
     (ctx.prevoutVerified = true ∧ ctx.snapshotBalance < pol.reserveFloor) ∨
     (orderWellFormed ctx.candidate = true ∧ searchEligible ctx.candidate ctx.liveOrders = true ∧
      pol.budget < ctx.settledPaid + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders))) ∨
     (orderWellFormed ctx.candidate = true ∧ searchEligible ctx.candidate ctx.liveOrders = true ∧
      ctx.prevoutVerified = true ∧
      ctx.snapshotBalance < pol.reserveFloor + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)))) →
    decideProposal pol ctx = Verdict.reject

end Aegis
