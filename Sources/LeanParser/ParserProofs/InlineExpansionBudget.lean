set_option warningAsError true

namespace ParserProofs.InlineExpansionBudget

structure Limits where
  work : Nat
  instructions : Nat
  expressions : Nat
  nesting : Nat
deriving Repr, DecidableEq

structure State where
  work : Nat
  nesting : Nat
  ancestry : List Nat
  inlineSymbols : List Nat
deriving Repr, DecidableEq

structure EnterResult where
  accepted : Bool
  state : State
deriving Repr, DecidableEq

def chargeWork (workLimit expressionLimit currentWork count expressionDelta : Nat) : Bool × Nat :=
  if count <= workLimit - currentWork && expressionDelta <= expressionLimit then
    (true, currentWork + count)
  else
    (false, currentWork)

def consumeWork (limits : Limits) (state : State) (count expressionDelta : Nat) : Bool × State :=
  let result := chargeWork limits.work limits.expressions state.work count expressionDelta
  if result.1 then
    (true, { state with work := result.2 })
  else
    (false, state)

def insertSymbol (symbol : Nat) (symbols : List Nat) : List Nat :=
  if symbols.contains symbol then symbols else symbols ++ [symbol]

def enter (limits : Limits) (state : State) (symbol bodyCount : Nat) (isInline : Bool) (expressionDelta : Nat) : EnterResult :=
  let ancestryCharge := chargeWork limits.work limits.expressions state.work state.ancestry.length expressionDelta
  if !ancestryCharge.1 then
    ⟨false, state⟩
  else
    let chargedState := { state with work := ancestryCharge.2 }
    if state.ancestry.contains symbol || state.nesting >= limits.nesting || bodyCount > limits.instructions then
      ⟨false, chargedState⟩
    else
      let bodyCharge := chargeWork limits.work limits.expressions chargedState.work (max 1 bodyCount) expressionDelta
      if !bodyCharge.1 then
        ⟨false, chargedState⟩
      else
        ⟨true, {
          work := bodyCharge.2
          nesting := state.nesting + 1
          ancestry := state.ancestry ++ [symbol]
          inlineSymbols := if isInline then insertSymbol symbol state.inlineSymbols else state.inlineSymbols
        }⟩

def leave (state : State) : State :=
  match state.ancestry with
  | [] => state
  | _ :: _ => { state with ancestry := state.ancestry.dropLast, nesting := state.nesting - 1 }

def permitsOutput (limits : Limits) (count expressionDelta : Nat) : Bool :=
  count <= limits.instructions && expressionDelta <= limits.expressions

def permitsAdditional (limits : Limits) (count outputCount expressionDelta : Nat) : Bool :=
  count <= limits.instructions - outputCount && count <= limits.expressions - expressionDelta

theorem consume_work_within_limit (limits : Limits) (state : State) (count expressionDelta : Nat)
    (within : state.work ≤ limits.work) (accepted : (consumeWork limits state count expressionDelta).1 = true) :
    (consumeWork limits state count expressionDelta).2.work ≤ limits.work := by
  unfold consumeWork chargeWork at accepted ⊢
  by_cases condition : count <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [condition] at accepted ⊢
    have both := Bool.and_eq_true_iff.mp condition
    have countWithin : count ≤ limits.work - state.work := of_decide_eq_true both.1
    have charged : count + state.work ≤ limits.work := Nat.add_le_of_le_sub within countWithin
    simpa [Nat.add_comm] using charged
  · simp [condition] at accepted

theorem leave_preserves_cumulative_state (state : State) :
    (leave state).work = state.work ∧ (leave state).inlineSymbols = state.inlineSymbols := by
  cases state
  case mk work nesting ancestry inlineSymbols =>
    cases ancestry <;> simp [leave]

theorem enter_rejects_reentry (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat) (member : symbol ∈ state.ancestry) :
    (enter limits state symbol bodyCount isInline expressionDelta).accepted = false := by
  unfold enter chargeWork
  by_cases chargeCondition : state.ancestry.length <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [chargeCondition, member]
  · simp [chargeCondition]


theorem enter_rejects_nesting_limit (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat) (atLimit : limits.nesting ≤ state.nesting) :
    (enter limits state symbol bodyCount isInline expressionDelta).accepted = false := by
  unfold enter chargeWork
  by_cases chargeCondition : state.ancestry.length <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [chargeCondition, atLimit]
  · simp [chargeCondition]

theorem enter_rejects_large_body (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat) (tooLarge : limits.instructions < bodyCount) :
    (enter limits state symbol bodyCount isInline expressionDelta).accepted = false := by
  unfold enter chargeWork
  by_cases chargeCondition : state.ancestry.length <= limits.work - state.work && expressionDelta <= limits.expressions
  · simp [chargeCondition, tooLarge]
  · simp [chargeCondition]

theorem enter_reentry_preserves_ancestry_charge (limits : Limits) (state : State) (symbol bodyCount : Nat)
    (isInline : Bool) (expressionDelta : Nat)
    (ancestryWithin : state.ancestry.length ≤ limits.work - state.work)
    (expressionsWithin : expressionDelta ≤ limits.expressions)
    (member : symbol ∈ state.ancestry) :
    (enter limits state symbol bodyCount isInline expressionDelta).state.work = state.work + state.ancestry.length := by
  unfold enter chargeWork
  simp [ancestryWithin, expressionsWithin, member]

theorem permits_output_bounds (limits : Limits) (count expressionDelta : Nat)
    (permitted : permitsOutput limits count expressionDelta = true) :
    count ≤ limits.instructions ∧ expressionDelta ≤ limits.expressions := by
  unfold permitsOutput at permitted
  have both := Bool.and_eq_true_iff.mp permitted
  exact ⟨of_decide_eq_true both.1, of_decide_eq_true both.2⟩

theorem permits_additional_bounds (limits : Limits) (count outputCount expressionDelta : Nat)
    (permitted : permitsAdditional limits count outputCount expressionDelta = true) :
    count ≤ limits.instructions - outputCount ∧ count ≤ limits.expressions - expressionDelta := by
  unfold permitsAdditional at permitted
  have both := Bool.and_eq_true_iff.mp permitted
  exact ⟨of_decide_eq_true both.1, of_decide_eq_true both.2⟩

end ParserProofs.InlineExpansionBudget
