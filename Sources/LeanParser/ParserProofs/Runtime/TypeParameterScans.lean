import ParserProofs.Runtime.ParameterPrefixes

set_option warningAsError true

namespace TypeArguments.FFI

structure TypeParameterDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
  deriving DecidableEq

def TypeParameterDepth.isAtTopLevel (depth : TypeParameterDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def TypeParameterDepth.track (depth : TypeParameterDepth) (kind : Kind) : TypeParameterDepth :=
  match kind with
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | .templateStart => { depth with template := depth.template + 1 }
  | .templateEnd => { depth with template := depth.template - 1 }
  | _ => depth

def inlineUpperBoundBoundary (input : Input) (index : Nat) (depth : TypeParameterDepth) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    if index < input.count then
      let kind := (input.get index).kind
      if depth.isAtTopLevel && (kind == .comma || kind == .closeAngle) then index
      else inlineUpperBoundBoundary input (index + 1) (depth.track kind) fuel
    else index
termination_by fuel => fuel

def inlineUpperBound (input : Input) (colonIndex : Nat) : Option (Nat × Nat) :=
  if (input.get colonIndex).kind != .colon then none
  else
    let start := colonIndex + 1
    some (start, inlineUpperBoundBoundary input start {} (input.count - start))

theorem inlineUpperBoundStartsAfterColon
    (colon : (input.get colonIndex).kind = .colon) :
    inlineUpperBound input colonIndex =
      some (colonIndex + 1,
        inlineUpperBoundBoundary input (colonIndex + 1) {} (input.count - (colonIndex + 1))) := by
  simp [inlineUpperBound, colon]

theorem inlineUpperBoundRejectsNonColon
    (notColon : (input.get colonIndex).kind ≠ .colon) :
    inlineUpperBound input colonIndex = none := by
  simp [inlineUpperBound, notColon]

theorem inlineUpperBoundBoundaryWithinInput
    (within : index ≤ input.count) :
    index ≤ inlineUpperBoundBoundary input index depth fuel ∧
      inlineUpperBoundBoundary input index depth fuel ≤ input.count := by
  induction fuel generalizing index depth with
  | zero => simp [inlineUpperBoundBoundary]; omega
  | succ fuel ih =>
    by_cases before : index < input.count
    · by_cases stop : depth.isAtTopLevel &&
          ((input.get index).kind == .comma || (input.get index).kind == .closeAngle)
      · simp only [inlineUpperBoundBoundary, if_pos before]
        rw [if_pos stop]
        exact ⟨Nat.le_refl _, Nat.le_of_lt before⟩
      · simp only [inlineUpperBoundBoundary, if_pos before]
        rw [if_neg stop]
        have bounds := ih (index := index + 1) (depth := depth.track (input.get index).kind) (by omega)
        exact ⟨by omega, bounds.2⟩
    · have endIndex : index = input.count := by omega
      simp only [inlineUpperBoundBoundary, if_neg before]
      exact ⟨Nat.le_refl _, by omega⟩

theorem inlineUpperBoundStopsAtTopLevelComma
    (within : index < input.count)
    (topLevel : depth.isAtTopLevel = true)
    (comma : (input.get index).kind = .comma) :
    inlineUpperBoundBoundary input index depth (fuel + 1) = index := by
  simp [inlineUpperBoundBoundary, within, topLevel, comma]

theorem inlineUpperBoundStopsAtTopLevelGreaterThan
    (within : index < input.count)
    (topLevel : depth.isAtTopLevel = true)
    (close : (input.get index).kind = .closeAngle) :
    inlineUpperBoundBoundary input index depth (fuel + 1) = index := by
  simp [inlineUpperBoundBoundary, within, topLevel, close]

theorem inlineUpperBoundPassesNestedComma
    (within : index < input.count)
    (nested : depth.isAtTopLevel = false)
    (comma : (input.get index).kind = .comma) :
    inlineUpperBoundBoundary input index depth (fuel + 1) =
      inlineUpperBoundBoundary input (index + 1) (depth.track .comma) fuel := by
  simp [inlineUpperBoundBoundary, within, nested, comma]

theorem inlineUpperBoundPassesNestedGreaterThan
    (within : index < input.count)
    (nested : depth.isAtTopLevel = false)
    (close : (input.get index).kind = .closeAngle) :
    inlineUpperBoundBoundary input index depth (fuel + 1) =
      inlineUpperBoundBoundary input (index + 1) (depth.track .closeAngle) fuel := by
  simp [inlineUpperBoundBoundary, within, nested, close]

inductive TypeParameterVariance where
  | invariant
  | contravariant
  | out
  deriving DecidableEq

inductive TypeParameterEvent where
  | annotation (start endIndex : Nat)
  | parameter (nameIndex : Nat) (bound : Option (Nat × Nat))
      (variance : TypeParameterVariance) (isReified : Bool)
  deriving DecidableEq

structure TypeParameterState where
  index : Nat := 0
  angleDepth : Nat := 0
  variance : TypeParameterVariance := .invariant
  isReified : Bool := false
  deriving DecidableEq

structure TypeParameterTransition where
  nextState : TypeParameterState
  event : Option TypeParameterEvent := none
  finished : Bool := false
  deriving DecidableEq

def typeParameterCursor (input : Input) (index proposed : Nat) : Nat :=
  min input.count (max (index + 1) proposed)

def typeParameterStep (input : Input) (state : TypeParameterState) : TypeParameterTransition :=
  if state.index >= input.count then ⟨state, none, true⟩
  else
    let token := input.get state.index
    let nextIndex := typeParameterCursor input state.index (state.index + 1)
    let reset := { state with index := nextIndex, variance := .invariant, isReified := false }
    if token.kind == .openAngle then
      ⟨{ state with index := nextIndex, angleDepth := state.angleDepth + 1 }, none, false⟩
    else if token.kind == .closeAngle then
      ⟨{ reset with angleDepth := state.angleDepth - 1 }, none, false⟩
    else if token.kind == .comma then
      ⟨reset, none, false⟩
    else if state.angleDepth != 1 then
      ⟨{ state with index := nextIndex }, none, false⟩
    else if token.kind == .at then
      match annotationTail input (state.index + 1) with
      | none => ⟨{ state with index := nextIndex }, none, false⟩
      | some annotationEnd =>
        let endIndex := typeParameterCursor input state.index annotationEnd
        ⟨{ state with index := endIndex }, some (.annotation state.index endIndex), false⟩
    else if token.kind == .varianceIn then
        ⟨{ state with index := nextIndex, variance := .contravariant }, none, false⟩
    else if token.kind == .varianceOut then
      ⟨{ state with index := nextIndex, variance := .out }, none, false⟩
    else if token.kind == .reifiedKeyword then
      ⟨{ state with index := nextIndex, isReified := true }, none, false⟩
    else if token.typeLikeName then
      let bound := inlineUpperBound input (state.index + 1)
      let endIndex := match bound with
        | none => nextIndex
        | some (_, boundEnd) => typeParameterCursor input state.index boundEnd
      ⟨{ reset with index := endIndex }, some (.parameter state.index bound state.variance state.isReified), false⟩
    else
      ⟨{ state with index := nextIndex }, none, false⟩

theorem typeParameterCursorAdvancesWithinInput
    (within : index < input.count) (proposed : Nat) :
    index < typeParameterCursor input index proposed ∧
      typeParameterCursor input index proposed ≤ input.count := by
  unfold typeParameterCursor
  omega

theorem typeParameterStepAdvancesWithinInput
    (within : state.index < input.count) :
    state.index < (typeParameterStep input state).nextState.index ∧
      (typeParameterStep input state).nextState.index ≤ input.count := by
  unfold typeParameterStep
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp only [notAtEnd, ↓reduceIte]
  repeat' first | split | split at *
  all_goals simp [typeParameterCursor] <;> omega

theorem typeParameterStepOpensNestedList
    (within : state.index < input.count)
    (opening : (input.get state.index).kind = .openAngle) :
    (typeParameterStep input state).nextState.angleDepth = state.angleDepth + 1 := by
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp [typeParameterStep, notAtEnd, opening, typeParameterCursor]

theorem typeParameterStepClosesAndResets
    (within : state.index < input.count)
    (closing : (input.get state.index).kind = .closeAngle) :
    (typeParameterStep input state).nextState.angleDepth = state.angleDepth - 1 ∧
      (typeParameterStep input state).nextState.variance = .invariant ∧
      (typeParameterStep input state).nextState.isReified = false := by
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp [typeParameterStep, notAtEnd, closing, typeParameterCursor]

theorem typeParameterStepCommaResets
    (within : state.index < input.count)
    (comma : (input.get state.index).kind = .comma) :
    (typeParameterStep input state).nextState.variance = .invariant ∧
      (typeParameterStep input state).nextState.isReified = false ∧
      (typeParameterStep input state).nextState.angleDepth = state.angleDepth ∧
      (typeParameterStep input state).event = none := by
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp [typeParameterStep, notAtEnd, comma, typeParameterCursor]

theorem typeParameterStepRecordsVarianceIn
    (within : state.index < input.count)
    (inside : state.angleDepth = 1)
    (varianceIn : (input.get state.index).kind = .varianceIn) :
    (typeParameterStep input state).nextState.variance = .contravariant ∧
      (typeParameterStep input state).event = none := by
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp [typeParameterStep, notAtEnd, inside, varianceIn]

theorem typeParameterStepRecordsVarianceOut
    (within : state.index < input.count)
    (inside : state.angleDepth = 1)
    (varianceOut : (input.get state.index).kind = .varianceOut) :
    (typeParameterStep input state).nextState.variance = .out ∧
      (typeParameterStep input state).event = none := by
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp [typeParameterStep, notAtEnd, inside, varianceOut]

theorem typeParameterStepRecordsReified
    (within : state.index < input.count)
    (inside : state.angleDepth = 1)
    (reified : (input.get state.index).kind = .reifiedKeyword) :
    (typeParameterStep input state).nextState.isReified = true ∧
      (typeParameterStep input state).event = none := by
  have notAtEnd : ¬ state.index ≥ input.count := by omega
  simp [typeParameterStep, notAtEnd, inside, reified]

def scanTypeParameterEvents (input : Input) (state : TypeParameterState) : Nat →
    TypeParameterState × List TypeParameterEvent
  | 0 => (state, [])
  | fuel + 1 =>
    let step := typeParameterStep input state
    if step.finished then (step.nextState, [])
    else
      let (finalState, events) := scanTypeParameterEvents input step.nextState fuel
      (finalState, step.event.toList ++ events)
termination_by fuel => fuel

end TypeArguments.FFI
