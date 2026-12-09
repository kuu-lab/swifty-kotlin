set_option warningAsError true

namespace ParserProofs.AnnotationTypeArgumentPlan

def actionSkip : Nat := 0
def actionInvalid : Nat := 1
def actionResolve : Nat := 2
def maxVariancePrefix : Nat := 2

structure ArgumentInput where
  variance : Nat
  bodyState : Nat
  singleStar : Bool
  hasRange : Bool
  rangeStart : Nat
  rangeEnd : Nat
  deriving Repr, DecidableEq

structure ArgumentDecision where
  action : Nat
  hasRange : Bool
  rangeStart : Nat
  rangeEnd : Nat
  deriving Repr, DecidableEq

structure Input where
  constructorKind : Nat
  aliasParameterCount : Nat
  nominalParameterCount : Nat
  lessThanStart : Nat
  lessThanEnd : Nat
  arguments : List ArgumentInput
  deriving Repr, DecidableEq

structure Plan where
  expectedCount : Nat
  hasArityMismatch : Bool
  lessThanStart : Nat
  lessThanEnd : Nat
  arguments : List ArgumentDecision
  deriving Repr, DecidableEq

def expectedCount (constructorKind aliasParameterCount nominalParameterCount : Nat) : Nat :=
  if constructorKind == 1 then aliasParameterCount else nominalParameterCount

def decideArgument (argument : ArgumentInput) : ArgumentDecision :=
  let action :=
    if argument.variance > maxVariancePrefix then actionInvalid
    else if argument.singleStar then actionSkip
    else if argument.bodyState == 2 then actionResolve
    else actionInvalid
  { action := action
    hasRange := argument.hasRange
    rangeStart := argument.rangeStart
    rangeEnd := argument.rangeEnd }

def plan (input : Input) : Plan :=
  let expected := expectedCount input.constructorKind input.aliasParameterCount input.nominalParameterCount
  { expectedCount := expected
    hasArityMismatch := input.arguments.length != expected
    lessThanStart := input.lessThanStart
    lessThanEnd := input.lessThanEnd
    arguments := input.arguments.map decideArgument }

theorem alias_arity_uses_resolved_alias_parameters_instance :
    expectedCount 1 2 7 = 2 ∧ expectedCount 0 2 7 = 7 := by native_decide

def aliasOneArgument : Input := { constructorKind := 1, aliasParameterCount := 1, nominalParameterCount := 2, lessThanStart := 10, lessThanEnd := 11, arguments := [{ variance := 0, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 11, rangeEnd := 14 }] }

def nominalOneArgument : Input := { constructorKind := 0, aliasParameterCount := 1, nominalParameterCount := 2, lessThanStart := 10, lessThanEnd := 11, arguments := [{ variance := 0, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 11, rangeEnd := 14 }] }

theorem arity_mismatch_is_selected_from_the_resolved_constructor_instance :
    (plan aliasOneArgument).hasArityMismatch = false ∧ (plan nominalOneArgument).hasArityMismatch = true := by
  native_decide

def projectedAndStarArguments : Input := { constructorKind := 0, aliasParameterCount := 0, nominalParameterCount := 4, lessThanStart := 20, lessThanEnd := 21, arguments := [
  { variance := 1, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 21, rangeEnd := 24 },
  { variance := 2, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 25, rangeEnd := 28 },
  { variance := 0, bodyState := 0, singleStar := true, hasRange := true, rangeStart := 29, rangeEnd := 30 }] }

theorem variance_and_star_arguments_preserve_their_individual_actions_instance :
    (plan projectedAndStarArguments).arguments.map ArgumentDecision.action = [actionResolve, actionResolve, actionSkip] := by
  native_decide

def malformedVarianceArgument : ArgumentInput := { variance := 3, bodyState := 2, singleStar := false, hasRange := true, rangeStart := 50, rangeEnd := 53 }

theorem malformed_variance_prefix_is_rejected_instance :
    (decideArgument malformedVarianceArgument).action = actionInvalid := by
  native_decide

def malformedArguments : Input := { constructorKind := 0, aliasParameterCount := 0, nominalParameterCount := 3, lessThanStart := 30, lessThanEnd := 31, arguments := [
  { variance := 0, bodyState := 0, singleStar := false, hasRange := false, rangeStart := 0, rangeEnd := 0 },
  { variance := 0, bodyState := 1, singleStar := false, hasRange := true, rangeStart := 32, rangeEnd := 38 },
  { variance := 2, bodyState := 3, singleStar := false, hasRange := true, rangeStart := 40, rangeEnd := 47 }] }

theorem empty_failed_and_partial_arguments_report_in_source_order_instance :
    (plan malformedArguments).arguments = [
      { action := actionInvalid, hasRange := false, rangeStart := 0, rangeEnd := 0 },
      { action := actionInvalid, hasRange := true, rangeStart := 32, rangeEnd := 38 },
      { action := actionInvalid, hasRange := true, rangeStart := 40, rangeEnd := 47 }] := by
  native_decide

end ParserProofs.AnnotationTypeArgumentPlan
