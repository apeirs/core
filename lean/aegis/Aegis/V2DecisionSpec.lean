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

/-- Discard byte-identical duplicate `Order` records while preserving first-seen catalogue order (`aegis/README.md` §2). -/
def dedupIdentical : List Order → List Order
  | [] => []
  | o :: rest => o :: (dedupIdentical rest).filter (fun x => !(x == o))

/-- True iff two non-identical `Order` records share the same `orderId` (`aegis/README.md` §2). -/
def hasOrderIdConflict : List Order → Bool
  | [] => false
  | o :: rest =>
    rest.any (fun x => (x.orderId == o.orderId) && !(x == o)) || hasOrderIdConflict rest

/-- True iff combined orders have no conflicting `orderId` records and at most 16 distinct orders (`aegis/README.md` §2). -/
def searchEligible (candidate : Order) (liveOrders : List Order) : Bool :=
  let raw := candidate :: liveOrders
  !(hasOrderIdConflict raw) && decide ((dedupIdentical raw).length ≤ 16)

/-- Reported `(Before, IfAuthorized, FurtherIfConfirmed, MinimumRetained)` amounts, short-circuiting to zeroes
    whenever conflicting identifiers or `> 16` distinct orders prevent a valid bounded search. -/
def reportAmounts (ctx : EvalContext) : Nat × Nat × Nat × Nat :=
  if searchEligible ctx.candidate ctx.liveOrders then
    let dedupLive := dedupIdentical ctx.liveOrders
    let dedupComb := dedupIdentical (ctx.candidate :: ctx.liveOrders)
    let maxLive := maxPending [] dedupLive
    let maxComb := maxPending [] dedupComb
    let further := maxPending (orderInputs ctx.candidate) dedupLive
    (ctx.settledPaid + maxLive, ctx.settledPaid + maxComb, further, ctx.snapshotBalance - maxComb)
  else
    (0, 0, 0, 0)

/-- True iff any input of `o` touches a protected reserve outpoint. -/
def orderTouchesProtected (protectedIds : List Nat) (o : Order) : Bool :=
  (orderInputs o).any (fun i => protectedIds.elem i)

/-- True iff the candidate or any live order touches a protected reserve outpoint. -/
def anyTouchesProtected (protectedIds : List Nat) (orders : List Order) : Bool :=
  orders.any (orderTouchesProtected protectedIds)

/-- BIP 68 block-based relative lock eligibility for the next candidate block (`tipHeight + 1 >= confirmHeight + delay`). -/
def bip68NextBlockEligible (confirmHeight delayBlocks tipHeight : Nat) : Bool :=
  decide (confirmHeight + delayBlocks ≤ tipHeight + 1)

/-- Deterministic fail-closed V2 decision rule: definite violations (`REJECT`) take precedence over missing evidence (`UNKNOWN`),
    while `> 16` distinct orders or conflicting `orderId` records short-circuit before exponential subset search. -/
def decideProposal (pol : Policy) (ctx : EvalContext) : Verdict :=
  let raw := ctx.candidate :: ctx.liveOrders
  let dedupComb := dedupIdentical raw
  let canSearch := searchEligible ctx.candidate ctx.liveOrders
  let candInputsClean := noDup (orderInputs ctx.candidate)
  let feeViolation := ctx.feeKnown && decide (pol.feeCap < ctx.feeSats)
  let protectedViolation := anyTouchesProtected pol.protectedOutpoints raw
  let maxPend := if canSearch then maxPending [] dedupComb else 0
  let knownBudgetViolation := canSearch && decide (pol.budget < ctx.settledPaid + maxPend)
  let knownFloorViolation :=
    canSearch && ctx.prevoutVerified && decide (ctx.snapshotBalance < pol.reserveFloor + maxPend)
  if !ctx.minimalEncoding || !ctx.prevoutConsistent || !ctx.recipientMatches ||
     !ctx.changeScriptMatches || !candInputsClean || feeViolation ||
     protectedViolation || knownBudgetViolation || knownFloorViolation then
    Verdict.reject
  else if !ctx.inProfile || !ctx.prevoutVerified || !ctx.feeKnown ||
          !ctx.changeControlKnown || !ctx.inventoryComplete || !ctx.withinOrderCap ||
          !canSearch then
    Verdict.unknown
  else
    Verdict.matchOk

/-- Locked Obligation V2a (Soundness): `MATCH` implies complete evidence, consistent unique order IDs,
    `<= 16` distinct orders, clean inputs, fee compliance, protected-outpoint avoidance, and universal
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
    hasOrderIdConflict (ctx.candidate :: ctx.liveOrders) = false ∧
    (dedupIdentical (ctx.candidate :: ctx.liveOrders)).length ≤ 16 ∧
    ctx.feeSats ≤ pol.feeCap ∧
    anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) = false ∧
    ctx.settledPaid + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) ≤ pol.budget ∧
    pol.reserveFloor + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)) ≤ ctx.snapshotBalance

/-- Locked Obligation V2b (Violation Precedence): Direct encoding, prevout, recipient, change-script,
    or protected-outpoint violations always produce `REJECT` (even on incomplete/oversized/conflicted inventories),
    and budget violations on search-eligible inventories produce `REJECT` even when `inventoryComplete = false` (`Case I`). -/
def V2ViolationPrecedenceStmt : Prop :=
  ∀ (pol : Policy) (ctx : EvalContext),
    (ctx.changeScriptMatches = false ∨
     ctx.recipientMatches = false ∨
     ctx.minimalEncoding = false ∨
     ctx.prevoutConsistent = false ∨
     anyTouchesProtected pol.protectedOutpoints (ctx.candidate :: ctx.liveOrders) = true ∨
     (searchEligible ctx.candidate ctx.liveOrders = true ∧
      pol.budget < ctx.settledPaid + maxPending [] (dedupIdentical (ctx.candidate :: ctx.liveOrders)))) →
    decideProposal pol ctx = Verdict.reject

end Aegis
