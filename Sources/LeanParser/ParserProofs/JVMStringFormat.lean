set_option warningAsError true

namespace ParserProofs.JVMStringFormat

/-- Wire status values for the typed String.format plan response. -/
def statusNotApplicable : Nat := 0
def statusApplicable : Nat := 1
def statusMalformed : Nat := 2

/-- Numeric tags used by the typed word encoding of evaluation steps. -/
def stepTagReceiver : Nat := 1
def stepTagFormat : Nat := 2
def stepTagValue : Nat := 3
def stepTagSpread : Nat := 4
def stepTagSnapshot : Nat := 5
def stepTagPack : Nat := 6
def stepTagCall : Nat := 7

/-- The call-site facts needed to recognize kotlin.String.Companion.format.
    Names and parent segments are interner IDs; Lean compares the IDs rather
    than a precomputed boolean so the exact-owner decision stays authoritative. -/
structure CallShape where
  symbolName : Nat
  formatName : Nat
  parentSegmentCount : Nat
  parentFirst : Nat
  parentSecond : Nat
  parentThird : Nat
  kotlinName : Nat
  stringName : Nat
  companionName : Nat
  argumentCount : Nat
  deriving Repr, DecidableEq

def parentIsStringCompanion (shape : CallShape) : Bool :=
  shape.parentSegmentCount == 3 &&
    shape.parentFirst == shape.kotlinName &&
    shape.parentSecond == shape.stringName &&
    shape.parentThird == shape.companionName

/-- The intrinsic applies only to `format` members whose owner is exactly
    `kotlin.String.Companion` and whose call supplies the format argument. -/
def applies (shape : CallShape) : Bool :=
  shape.symbolName == shape.formatName &&
    parentIsStringCompanion shape &&
    shape.argumentCount != 0

/-- One ordered action in the evaluation plan. `value`, `spread`, and
    `snapshot` indices are zero-based positions in the vararg tail, not in the
    full argument list. -/
inductive EvaluationStep where
  | receiver
  | format
  | value (index : Nat)
  | spread (index : Nat)
  | snapshot (index : Nat)
  | pack
  | call
  deriving Repr, DecidableEq

def argumentStepsFrom (spreadFlags : List Bool) (index : Nat) : List EvaluationStep :=
  match spreadFlags with
  | [] => []
  | false :: rest => .value index :: argumentStepsFrom rest (index + 1)
  | true :: rest => .spread index :: .snapshot index :: argumentStepsFrom rest (index + 1)

private def argumentStepsFromRev : List Bool → Nat → List EvaluationStep → List EvaluationStep
  | [], _, acc => acc.reverse
  | false :: rest, index, acc =>
    argumentStepsFromRev rest (index + 1) (.value index :: acc)
  | true :: rest, index, acc =>
    argumentStepsFromRev rest (index + 1) (.snapshot index :: .spread index :: acc)

private theorem argumentStepsFromRev_eq :
    ∀ (spreadFlags : List Bool) (index : Nat) (acc : List EvaluationStep),
      argumentStepsFromRev spreadFlags index acc =
        acc.reverse ++ argumentStepsFrom spreadFlags index := by
  intro spreadFlags
  induction spreadFlags with
  | nil =>
    intro index acc
    simp [argumentStepsFromRev, argumentStepsFrom]
  | cons head rest ih =>
    intro index acc
    cases head
    · simp only [argumentStepsFromRev, argumentStepsFrom]
      rw [ih (index + 1) (.value index :: acc)]
      simp [List.reverse_cons, List.append_assoc]
    · simp only [argumentStepsFromRev, argumentStepsFrom]
      rw [ih (index + 1) (.snapshot index :: .spread index :: acc)]
      simp [List.reverse_cons, List.append_assoc]

private def argumentStepsFromTR (spreadFlags : List Bool) (index : Nat) : List EvaluationStep :=
  argumentStepsFromRev spreadFlags index []

@[csimp] private theorem argumentStepsFrom_eq_argumentStepsFromTR :
    @argumentStepsFrom = @argumentStepsFromTR := by
  funext spreadFlags index
  rw [argumentStepsFromTR, argumentStepsFromRev_eq]
  simp

/-- Receiver, format argument, vararg tail, packing, and invocation in Kotlin
    source-evaluation order. A spread argument is copied immediately after its
    own evaluation, before any later argument can mutate the source array. -/
def evaluationSteps (hasReceiver : Bool) (spreadFlags : List Bool) : List EvaluationStep :=
  (if hasReceiver then [EvaluationStep.receiver] else []) ++
    [EvaluationStep.format] ++
    argumentStepsFrom spreadFlags 0 ++
    [EvaluationStep.pack, EvaluationStep.call]

/-- The vararg portion is a sequence of either one normal-value block or an
    adjacent spread/snapshot pair with the same argument index. -/
def validArgumentBlocks : List EvaluationStep → Prop
  | [] => True
  | .value _ :: rest => validArgumentBlocks rest
  | .spread outer :: .snapshot inner :: rest =>
    outer = inner ∧ validArgumentBlocks rest
  | _ => False

theorem argumentStepsFrom_valid_blocks : ∀ (spreadFlags : List Bool) (start : Nat),
    validArgumentBlocks (argumentStepsFrom spreadFlags start) := by
  intro spreadFlags
  induction spreadFlags with
  | nil => intro start; exact True.intro
  | cons head rest ih =>
    intro start
    cases head
    · simp [argumentStepsFrom, validArgumentBlocks]
      exact ih (start + 1)
    · simp [argumentStepsFrom, validArgumentBlocks]
      exact ih (start + 1)

/-- Indices at which vararg argument expressions are evaluated. Snapshot and
    fixed epilogue steps do not evaluate source arguments and are omitted. -/
def evaluationIndices : List EvaluationStep → List Nat
  | [] => []
  | .value index :: rest => index :: evaluationIndices rest
  | .spread index :: rest => index :: evaluationIndices rest
  | _ :: rest => evaluationIndices rest

/-- Zero-based positions of all vararg arguments in source order. -/
def argumentPositions : List Bool → Nat → List Nat
  | [], _ => []
  | _ :: rest, index => index :: argumentPositions rest (index + 1)

/-- Spread snapshots do not reorder evaluation: the argument-expression steps
    are exactly the zero-based vararg positions in source order. -/
theorem argumentStepsFrom_indices : ∀ (spreadFlags : List Bool) (start : Nat),
    evaluationIndices (argumentStepsFrom spreadFlags start) = argumentPositions spreadFlags start := by
  intro spreadFlags
  induction spreadFlags with
  | nil => intro start; rfl
  | cons head rest ih =>
    intro start
    cases head
    · show start :: evaluationIndices (argumentStepsFrom rest (start + 1)) =
        start :: argumentPositions rest (start + 1)
      exact congrArg (start :: ·) (ih (start + 1))
    · show start :: evaluationIndices (argumentStepsFrom rest (start + 1)) =
        start :: argumentPositions rest (start + 1)
      exact congrArg (start :: ·) (ih (start + 1))

def stepTag : EvaluationStep → Nat
  | .receiver => stepTagReceiver
  | .format => stepTagFormat
  | .value _ => stepTagValue
  | .spread _ => stepTagSpread
  | .snapshot _ => stepTagSnapshot
  | .pack => stepTagPack
  | .call => stepTagCall

def stepIndex : EvaluationStep → Nat
  | .value index => index
  | .spread index => index
  | .snapshot index => index
  | _ => 0

def encodeSteps : List EvaluationStep → List Nat
  | [] => []
  | step :: rest => stepTag step :: stepIndex step :: encodeSteps rest

private def encodeStepsRev : List EvaluationStep → List Nat → List Nat
  | [], acc => acc.reverse
  | step :: rest, acc =>
    encodeStepsRev rest (stepIndex step :: stepTag step :: acc)

private theorem encodeStepsRev_eq :
    ∀ (steps : List EvaluationStep) (acc : List Nat),
      encodeStepsRev steps acc = acc.reverse ++ encodeSteps steps := by
  intro steps
  induction steps with
  | nil =>
    intro acc
    simp [encodeStepsRev, encodeSteps]
  | cons step rest ih =>
    intro acc
    simp only [encodeStepsRev, encodeSteps]
    rw [ih (stepIndex step :: stepTag step :: acc)]
    simp [List.reverse_cons, List.append_assoc]

private def encodeStepsTR (steps : List EvaluationStep) : List Nat :=
  encodeStepsRev steps []

@[csimp] private theorem encodeSteps_eq_encodeStepsTR : @encodeSteps = @encodeStepsTR := by
  funext steps
  rw [encodeStepsTR, encodeStepsRev_eq]
  simp

/-- Response layout: `[1, stepCount] + [tag, index]...` for an applicable
    intrinsic, `[0]` for a call shape owned by user or unrelated declarations. -/
def encodeDecision (applicable : Bool) (steps : List EvaluationStep) : List Nat :=
  if applicable then
    [statusApplicable, steps.length] ++ encodeSteps steps
  else
    [statusNotApplicable]

theorem exact_companion_format_is_applicable_instance :
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = true := by native_decide

theorem same_name_user_declarations_are_not_applicable_instance :
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 3, parentFirst := 9, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = false ∧
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 4, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = false := by native_decide

theorem other_names_and_missing_format_argument_are_not_applicable_instance :
    applies {
      symbolName := 41, formatName := 40,
      parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 2
    } = false ∧
    applies {
      symbolName := 40, formatName := 40,
      parentSegmentCount := 3, parentFirst := 1, parentSecond := 2, parentThird := 3,
      kotlinName := 1, stringName := 2, companionName := 3,
      argumentCount := 0
    } = false := by native_decide

theorem spread_snapshots_are_immediate_and_left_to_right_instance :
    evaluationSteps true [true, false, true] =
      [.receiver, .format,
       .spread 0, .snapshot 0,
       .value 1,
       .spread 2, .snapshot 2,
       .pack, .call] := by native_decide

theorem receiverless_normal_arguments_have_no_snapshots_instance :
    evaluationSteps false [false, false] =
      [.format, .value 0, .value 1, .pack, .call] := by native_decide

theorem encoded_plan_has_step_count_and_pairs_instance :
    encodeDecision true (evaluationSteps false [true]) =
      [1, 5, 2, 0, 4, 0, 5, 0, 6, 0, 7, 0] := by native_decide

end ParserProofs.JVMStringFormat
