import ParserProofs.TypeVarianceBounds

namespace ParserProofs.MemberWriteApproximation

inductive Bound where
  | lower
  | upper
  deriving DecidableEq

inductive Projection where
  | invariant
  | out
  | input
  | star

inductive BoundSource where
  | argument
  | declared
  | nothing

def receiverBounds : Projection → BoundSource × BoundSource
  | .invariant => (.argument, .argument)
  | .out => (.nothing, .argument)
  | .input => (.argument, .declared)
  | .star => (.nothing, .declared)

def nestedBound (bound : Bound) (variance : CaptureVariance) : Option Bound :=
  let position := match bound with
    | .lower => CaptureVariance.input
    | .upper => CaptureVariance.out
  match composeVariance position variance with
  | .input => some .lower
  | .out => some .upper
  | .invariant => none

def argumentPlan (bound : Bound) (declaration : CaptureVariance) :
    Projection → Option Bound
  | .invariant => nestedBound bound declaration
  | .out => nestedBound bound .out
  | .input => nestedBound bound .input
  | .star => none

inductive InvariantResult where
  | exact
  | out
  | input
  | nothing
  | nullableAny

def resolveInvariant
    (bound : Bound) (equal lowerIsBottom canProject : Bool) : InvariantResult :=
  if equal then .exact
  else if bound = .lower then .nothing
  else if !canProject then .nullableAny
  else if lowerIsBottom then .out
  else .input

inductive CycleResult where
  | nothing
  | nullableAny

def resolveCycle : Bound → CycleResult
  | .lower => .nothing
  | .upper => .nullableAny

theorem contravariant_argument_flips (bound : Bound) (variance : CaptureVariance) :
    argumentPlan bound variance .input = some (match bound with
      | .lower => .upper
      | .upper => .lower) := by
  cases bound <;> rfl

theorem invariant_argument_needs_both_bounds (bound : Bound) :
    argumentPlan bound .invariant .invariant = none := by
  cases bound <;> rfl

theorem different_invariant_lower_bounds_collapse (bottom projectable : Bool) :
    resolveInvariant .lower false bottom projectable = .nothing := rfl

theorem different_invariant_uppers_project_out_at_bottom :
    resolveInvariant .upper false true true = .out := rfl

theorem different_invariant_uppers_project_in_above_bottom :
    resolveInvariant .upper false false true = .input := rfl

theorem unavailable_projection_yields_nullable_any (bottom : Bool) :
    resolveInvariant .upper false bottom false = .nullableAny := by
  cases bottom <;> rfl

end ParserProofs.MemberWriteApproximation
