namespace Aegis

/-- Order record derived from verified transaction inputs and independently matched owner-only change. -/
structure Order where
  orderId : Nat
  firstInput : Nat
  otherInputs : List Nat
  verifiedInputSum : Nat
  matchedOwnerChange : Nat
  deriving Repr, DecidableEq

/-- Every order consumes a nonempty list of outpoint identifiers. -/
def orderInputs (o : Order) : List Nat :=
  o.firstInput :: o.otherInputs

/-- Order debit equals verified input value minus independently matched owner-only change (`aegis/README.md` §1). -/
def orderDebit (o : Order) : Nat :=
  o.verifiedInputSum - o.matchedOwnerChange

/-- Concatenate inputs consumed across a list of orders. -/
def allInputs : List Order → List Nat
  | [] => []
  | o :: rest => orderInputs o ++ allInputs rest

/-- Sum of debits across a selected subset of orders. -/
def subsetDebit : List Order → Nat
  | [] => 0
  | o :: rest => orderDebit o + subsetDebit rest

/-- Executable duplicate-freeness over `Nat` identifiers (pure Prelude, zero external deps). -/
def noDup : List Nat → Bool
  | [] => true
  | x :: xs => !(xs.elem x) && noDup xs

/-- Well-formedness of a decoded order record: duplicate-free inputs and change not exceeding verified inputs. -/
def orderWellFormed (o : Order) : Bool :=
  noDup (orderInputs o) && decide (o.matchedOwnerChange ≤ o.verifiedInputSum)

/-- Declarative sublist relation preserving catalogue order. -/
inductive IsSublist {α : Type} : List α → List α → Prop
  | nil : IsSublist [] []
  | skip (x : α) {l₁ l₂ : List α} : IsSublist l₁ l₂ → IsSublist l₁ (x :: l₂)
  | cons (x : α) {l₁ l₂ : List α} : IsSublist l₁ l₂ → IsSublist (x :: l₁) (x :: l₂)

/-- Feasible joint selection: order-preserving sublist with pairwise-disjoint inputs disjoint from `used`. -/
def Feasible (used : List Nat) (menu picked : List Order) : Prop :=
  IsSublist picked menu ∧ noDup (used ++ allInputs picked) = true

/-- Exact exhaustive subset search returning the maximum pending debit over `menu` given already-used inputs `used`. -/
def maxPending (used : List Nat) : List Order → Nat
  | [] => 0
  | o :: rest =>
    let skip := maxPending used rest
    if noDup (used ++ orderInputs o) then
      Nat.max skip (orderDebit o + maxPending (used ++ orderInputs o) rest)
    else
      skip

/-- `Before` exposure: settled `paid` plus maximum pending debit across existing live orders `E`. -/
def beforeExposure (paid : Nat) (liveOrders : List Order) : Nat :=
  paid + maxPending [] liveOrders

/-- `If authorized` exposure: settled `paid` plus maximum pending debit across `{p} ∪ E`. -/
def ifAuthorizedExposure (paid : Nat) (candidate : Order) (liveOrders : List Order) : Nat :=
  paid + maxPending [] (candidate :: liveOrders)

/-- `Further debit if p confirms`: maximum additional pending debit from orders disjoint from `p`'s inputs. -/
def furtherIfConfirmed (candidate : Order) (liveOrders : List Order) : Nat :=
  maxPending (orderInputs candidate) liveOrders

/-- `Minimum retained if authorized`: snapshot balance `B` minus maximum pending debit across `{p} ∪ E`. -/
def minRetained (snapshotBalance : Nat) (candidate : Order) (liveOrders : List Order) : Nat :=
  snapshotBalance - maxPending [] (candidate :: liveOrders)

/-- Locked Obligation V1: `maxPending` is both an upper bound on every feasible subset and attained by a feasible witness. -/
def V1MaxPendingExactStmt : Prop :=
  ∀ (used : List Nat) (menu : List Order),
    noDup used = true →
    (∀ picked, Feasible used menu picked → subsetDebit picked ≤ maxPending used menu) ∧
    (∃ picked, Feasible used menu picked ∧ subsetDebit picked = maxPending used menu)

end Aegis
