import ParserProofs.Runtime.TypeArgumentScans

set_option warningAsError true

namespace ParserProofs.TypeRefArgumentSteps

open TypeArguments.FFI

inductive Phase where
  | opening
  | firstArgument
  | afterComma
  | afterArgument
  deriving DecidableEq, Repr

inductive Action where
  | reject
  | opened
  | close
  | comma
  | star
  | invariant
  | inProjection
  | outProjection
  deriving DecidableEq, Repr

def decide (phase : Phase) (kind : Kind) : Action :=
  match phase, kind with
  | _, .eof => .reject
  | .opening, .openAngle => .opened
  | .opening, _ => .reject
  | .firstArgument, .closeAngle => .reject
  | .firstArgument, .comma => .reject
  | .firstArgument, .star => .star
  | .firstArgument, .varianceIn => .inProjection
  | .firstArgument, .varianceOut => .outProjection
  | .firstArgument, _ => .invariant
  | .afterComma, .closeAngle => .close
  | .afterComma, .comma => .reject
  | .afterComma, .star => .star
  | .afterComma, .varianceIn => .inProjection
  | .afterComma, .varianceOut => .outProjection
  | .afterComma, _ => .invariant
  | .afterArgument, .closeAngle => .close
  | .afterArgument, .comma => .comma
  | .afterArgument, _ => .reject

def phaseFromCode : UInt8 → Option Phase
  | 0 => some .opening
  | 1 => some .firstArgument
  | 2 => some .afterComma
  | 3 => some .afterArgument
  | _ => none

def actionCode : Action → UInt8
  | .reject => 0
  | .opened => 1
  | .close => 2
  | .comma => 3
  | .star => 4
  | .invariant => 5
  | .inProjection => 6
  | .outProjection => 7

def decideCode (phase kind : UInt8) : UInt8 :=
  match phaseFromCode phase with
  | none => 0
  | some phase => actionCode (decide phase (decodeKind kind))

def cursorAfter (index parsedTypeEnd : Nat) (action : Action) : Nat :=
  match action with
  | .opened | .close | .comma | .star => index + 1
  | .invariant | .inProjection | .outProjection => parsedTypeEnd
  | .reject => index

theorem openerRequiresLessThan :
    decide .opening .openAngle = .opened := by
  rfl

theorem openerRejectsOtherTokens (kind : Kind) (notOpen : kind ≠ .openAngle) :
    decide .opening kind = .reject := by
  cases kind <;> simp_all [decide]

theorem firstArgumentCannotCloseEmptyList :
    decide .firstArgument .closeAngle = .reject := by
  rfl

theorem commaCannotStartFirstOrFollowingArgument :
    decide .firstArgument .comma = .reject ∧ decide .afterComma .comma = .reject := by
  constructor <;> rfl

theorem commaSeparatesCompletedArgument :
    decide .afterArgument .comma = .comma := by
  rfl

theorem closeEndsCompletedOrTrailingCommaList :
    decide .afterArgument .closeAngle = .close ∧ decide .afterComma .closeAngle = .close := by
  constructor <;> rfl

theorem starStartsAnArgument (phase : Phase) :
    decide phase .star = .star ↔ phase = .firstArgument ∨ phase = .afterComma := by
  cases phase <;> simp [decide]

theorem varianceStartsAnArgument (phase : Phase) :
    (decide phase .varianceIn = .inProjection ∧ decide phase .varianceOut = .outProjection) ↔
      phase = .firstArgument ∨ phase = .afterComma := by
  cases phase <;> simp [decide]

theorem ordinaryAndNestedTypeHeadsStayWithSwift (kind : Kind)
    (notControl : kind ≠ .eof ∧ kind ≠ .closeAngle ∧ kind ≠ .comma ∧
      kind ≠ .star ∧ kind ≠ .varianceIn ∧ kind ≠ .varianceOut) :
    decide .firstArgument kind = .invariant ∧ decide .afterComma kind = .invariant := by
  rcases notControl with ⟨notEOF, notClose, notComma, notStar, notIn, notOut⟩
  cases kind <;> simp_all [decide]

theorem eofStopsAtCurrentCursor (phase : Phase) (index parsedTypeEnd : Nat) :
    decide phase .eof = .reject ∧ cursorAfter index parsedTypeEnd .reject = index := by
  cases phase <;> exact ⟨rfl, rfl⟩

theorem closeConsumesExactlyOneToken (index parsedTypeEnd : Nat) :
    cursorAfter index parsedTypeEnd .close = index + 1 := by
  rfl

theorem commaConsumesExactlyOneToken (index parsedTypeEnd : Nat) :
    cursorAfter index parsedTypeEnd .comma = index + 1 := by
  rfl

theorem directContinuationsAdvance (index parsedTypeEnd : Nat) (action : Action)
    (direct : action = .opened ∨ action = .comma ∨ action = .star) :
    index < cursorAfter index parsedTypeEnd action := by
  rcases direct with rfl | rfl | rfl <;> simp [cursorAfter]

theorem invariantTypeParserMustAdvance (index parsedTypeEnd : Nat)
    (progress : index < parsedTypeEnd) :
    index < cursorAfter index parsedTypeEnd .invariant := by
  simpa [cursorAfter] using progress

theorem projectedTypeParserMustAdvancePastModifier (index parsedTypeEnd : Nat)
    (progress : index + 1 < parsedTypeEnd) :
    index < cursorAfter index parsedTypeEnd .inProjection ∧
      index < cursorAfter index parsedTypeEnd .outProjection := by
  constructor <;> simp [cursorAfter] <;> omega

end ParserProofs.TypeRefArgumentSteps
