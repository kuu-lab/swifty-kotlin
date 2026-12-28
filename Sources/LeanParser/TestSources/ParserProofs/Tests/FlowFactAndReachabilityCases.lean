import ParserProofs.Runtime.ClassInitializationRuntime
import ParserProofs.Runtime.IndependentScalarExpressions
import ParserProofs.AssignmentCallPlans
import ParserProofs.Runtime.FlowFactRuntime
import ParserProofs.Runtime.SemaObjectsVisibilityRuntime
import ParserProofs.TopLevelFunctionReachability

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.AssignmentOverloadEligibility

open ParserProofs.AssignmentOverloadEligibility
open ParserProofs.CoroutineReachability

example : hasReachableMark #[[2], [], [3], [2]] = false := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

example : hasReachableMark #[[2], [], [3], [2, 4], [1]] = true := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

example : hasReachableMark #[[2], [], [3, 4], [5], [5], [1]] = true := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

example : hasReachableMark #[[2], [], [3, 4], [5], [5], [], [1]] = false := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

end ParserProofs.Tests.AssignmentOverloadEligibility
end

section

/- Original test module: ContractInferenceCases. -/

section

/-! ## CallsInPlacePromotionWordPlan -/


namespace ParserProofs.Tests.CallsInPlacePromotionWordPlan

open ParserProofs.Runtime.CallsInPlacePromotionFFI

private def call (safe kind : UInt64) : Input :=
  ⟨#[safe, 1, 7, 1, 1, 0, 1, 7, kind, 2, 1, 23, 2, 41, 41]⟩

#guard (run (call 0 3)).symbols == #[41]
#guard (run (call 0 2)).symbols == #[41]
#guard (run (call 0 1)).valid && (run (call 0 1)).symbols.isEmpty
#guard (run (call 0 0)).valid && (run (call 0 0)).symbols.isEmpty
#guard (run (call 1 3)).valid && (run (call 1 3)).symbols.isEmpty
#guard !(run (call 2 3)).valid
#guard !(run (call 0 4)).valid
#guard !(run ⟨(call 0 3).words.push 1⟩).valid
#guard !(run ⟨#[0, 18446744073709551615]⟩).valid
#guard !(run ⟨#[0, 0, 0, 0, 1, 2, 9]⟩).valid

#guard (run ⟨#[0, 0, 0, 0, 0]⟩).valid && (run ⟨#[0, 0, 0, 0, 0]⟩).symbols.isEmpty
#guard (run ⟨#[0, 0, 0, 0, 2, 0, 0]⟩).valid && (run ⟨#[0, 0, 0, 0, 2, 0, 0]⟩).symbols.isEmpty
#guard (run ⟨(((call 0 3).words.setIfInBounds 13 0xffffffffffffffff).setIfInBounds 14 0xffffffffffffffff)⟩).symbols ==
  #[0xffffffffffffffff]
#guard (List.range (call 0 3).words.size).all fun n => !(run ⟨(call 0 3).words.extract 0 n⟩).valid
#guard
  ([#[0, 0, 0xffffffffffffffff], #[0, 0, 0, 0xffffffffffffffff],
    #[0, 0, 0, 0, 0xffffffffffffffff], #[0, 0, 0, 0, 1, 0xffffffffffffffff],
    #[0, 0, 1, 0], #[0, 0, 0, 1, 0], #[0, 0, 0, 0, 1, 1]] : List (Array UInt64)).all
    fun words => !(run ⟨words⟩).valid

end ParserProofs.Tests.CallsInPlacePromotionWordPlan

end

section

/-! ## ContractImplicationPlan -/

namespace ParserProofs.Tests.ContractImplicationPlan

open ParserProofs.ContractImplicationPlan
open ParserProofs.Runtime.ContractImplicationPlan

private def conditions : List ReturnCondition :=
  [.normally, .returnsTrue, .returnsFalse, .returnsNull, .returnsNotNull]

example : conditions.map (fun condition => conditions.map (appliesToReturn condition)) = [
    [true, true, true, true, true],
    [false, true, false, false, false],
    [false, false, true, false, false],
    [false, false, false, true, false],
    [false, true, true, false, true]] := by decide

private def mixedEffects : ScanInput := {
  words := #[
    2, 0, 0, 0, 0,
    1, 0, 1, 2, 0,
    0, 1, 0, 0, 0,
    4, 0, 0, 3, 1,
    1, 0, 1, 3, 0,
    1, 0, 2, 0, 0,
    1, 0, 3, 0, 0,
    1, 0, 0, 1, 0,
    1, 0, 0, 1, 0,
    0, 1, 1, 0, 4, 2, 0, 2]
  effectCount := 9
  argumentCount := 2
  hasReceiverType := true
  hasMemberReceiver := true
  result := 1
}

example : (run mixedEffects).words = #[2, 0, 1, 0, 2, 2, 3, 1, 3, 1, 1, 7, 1, 1, 8] :=
  by native_decide

example : (run { mixedEffects with hasReceiverType := false }).words =
    #[2, 0, 1, 3, 1, 3, 1, 1, 7, 1, 1, 8] := by native_decide

example : (run { mixedEffects with hasMemberReceiver := false }).words =
    #[2, 0, 1, 3, 1, 3, 1, 1, 7, 1, 1, 8] := by native_decide

end ParserProofs.Tests.ContractImplicationPlan

end

end

section

/- Original test module: FunctionFlowAndReachabilityCases. -/

section

/- Original module: LocalFunctionFlowFacts. -/

namespace ParserProofs.Tests.LocalFunctionFlowFacts

open ParserProofs.LocalFunctionFlowFacts
open ParserProofs.Runtime.LocalFunctionFlowFacts

example : inherits true (.mutableLocal true) [true, true] = true := rfl
example : inherits true (.mutableLocal false) [true] = false := rfl
example : inherits true (.immutableLocal true) [true] = false := rfl
example : inherits true (.immutableLocal false) [] = true := rfl
example : inherits false (.immutableLocal false) [] = false := rfl
example : inherits true (.property false) [] = false := rfl
example : inherits true (.property true) [] = true := rfl
example : inherits true .receiver [true, false, true] = false := rfl
example : inherits true .unsupported [] = false := rfl

example : (run ⟨#[1, 3, 0, 0, 1, 0, 1, 3, 1, 0, 1, 1, 1, 0, 1, 1], 3⟩).inherited
    = #[1, 0, 1] := by native_decide
example : (run ⟨#[1, 3, 0, 2, 1], 1⟩).inherited = #[] := by native_decide
example : (run ⟨#[1, 3, 0, 0, 1], 1⟩).inherited = #[] := by native_decide
example : (run ⟨#[1, 5, 0, 0], 1⟩).inherited = #[] := by native_decide

end ParserProofs.Tests.LocalFunctionFlowFacts

end

section

/- Original module: TopLevelFunctionReachability. -/

namespace ParserProofs.Tests.TopLevelFunctionReachability

open ParserProofs.TopLevelFunctionReachability

private def unit (name : Nat) (occurrences : List Nat) : TLRUnit := { name, occurrences }

private def units : Array TLRUnit := #[
  unit 0 [1],       -- used calls helper
  unit 1 [],        -- helper
  unit 2 [],        -- isolated unused
  unit 3 [4],       -- cycleA
  unit 4 [3],       -- cycleB
  unit 5 [],        -- overload/1
  unit 5 []         -- overload/2
]

example : tlrReachablePositions 6 [0] units = [0, 1] := by
  simp [tlrReachablePositions, tlrReachable, tlrUnitAt, tlrGraph, tlrAddRoot, tlrAddOccurrence, tlrAddEdge,
    units, unit, CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors]
  decide

-- An isolated mutually recursive cycle remains omitted.
example : tlrOmittedPositions 6 [0] units = [2, 3, 4, 5, 6] := by
  simp [tlrOmittedPositions, tlrReachable, tlrUnitAt, tlrGraph, tlrAddRoot, tlrAddOccurrence, tlrAddEdge,
    units, unit, CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors]
  decide

-- A reachable mutually recursive cycle terminates and marks both sides reachable.
example : tlrReachablePositions 6 [3] units = [3, 4] := by
  simp [tlrReachablePositions, tlrReachable, tlrUnitAt, tlrGraph, tlrAddRoot, tlrAddOccurrence, tlrAddEdge,
    units, unit, CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors]
  decide

example : tlrOmittedPositions 6 [3] units = [0, 1, 2, 5, 6] := by
  simp [tlrOmittedPositions, tlrReachable, tlrUnitAt, tlrGraph, tlrAddRoot, tlrAddOccurrence, tlrAddEdge,
    units, unit, CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors]
  decide

-- Same-name overloads share one verdict.
example : tlrReachable 6 [0] units 5 = tlrReachable 6 [0] units 6 := by
  simp [tlrReachable, tlrUnitAt, units, unit]

example : tlrReachable 6 [5] units 5 = true ∧ tlrReachable 6 [5] units 6 = true := by
  simp [tlrReachable, tlrUnitAt, tlrGraph, tlrAddRoot, tlrAddOccurrence, tlrAddEdge,
    units, unit, CoroutineReachability.blockOrder, CoroutineReachability.reachableMask,
    CoroutineReachability.initial, CoroutineReachability.visit, CoroutineReachability.successors]

end ParserProofs.Tests.TopLevelFunctionReachability

end

end

section
namespace ParserProofs.Tests.SupertypeCompanionReachability

open ParserProofs.SupertypeCompanionInit

private def graph : Graph := #[
  ⟨.classLike, false, [], [1, 2, 3]⟩,
  ⟨.classLike, false, [], [2]⟩,
  ⟨.interface, true, [false], []⟩,
  ⟨.classLike, true, [], []⟩]

private def cycle : Graph := #[
  ⟨.classLike, false, [], [1]⟩,
  ⟨.classLike, false, [], [0, 2, 2]⟩,
  ⟨.classLike, true, [], []⟩]

#guard plan graph 99 == [2, 3]
#guard plan graph 3 == [2]
#guard plan cycle 99 == [2]
#guard plan #[⟨.classLike, false, [], [99]⟩] 99 == []
#guard plan #[] 0 == []

private def wireGraph : Array UInt64 := #[1,0,0,3,1,2,3, 1,0,0,1,2, 2,1,1,0,0, 1,1,0,0]

#guard
  let r := ParserProofs.Runtime.SupertypeCompanionInit.run ⟨wireGraph, 99, 4⟩
  r.valid == 1 && r.order == #[2,3]
#guard
  let r := ParserProofs.Runtime.SupertypeCompanionInit.run ⟨wireGraph, 3, 4⟩
  r.valid == 1 && r.order == #[2]
#guard
  let r := ParserProofs.Runtime.SupertypeCompanionInit.run ⟨wireGraph.push 0, 99, 4⟩
  r.valid == 0 && r.order.isEmpty

end ParserProofs.Tests.SupertypeCompanionReachability
end

section

namespace ParserProofs.Tests.IndependentScalarExpressionWire

open ParserProofs.Runtime.IndependentScalarExpressions

private def scan (words : Array UInt64) : UInt8 × UInt8 × Array UInt64 :=
  let result := run ⟨words⟩
  (result.valid, result.eligible, result.expressions)

private def frame : Array UInt64 :=
  #[2, 77, 31, 1, 0, 0, 0, 0, 0, 0, 1, 0, 1, 0, 42, 0, 0, 0, 0, 0]

#guard scan frame == (1, 1, #[42])
#guard scan (frame.setIfInBounds 14 0xffffffffffffffff) == (1, 1, #[0xffffffffffffffff])
#guard scan (frame.setIfInBounds 1 0) == (1, 0, #[])
#guard scan #[2, 77, 31, 1, 0, 0, 0, 0, 0, 0, 0, 0] == (1, 1, #[])
#guard scan #[2, 77, 31, 1, 0, 0, 0, 0, 0, 0, 2, 1, 1, 2,
  0, 99, 0, 0, 0, 0, 0, 14, 42, 0, 0, 0, 0, 2, 0, 0] == (1, 1, #[99, 42])
#guard scan #[] == (0, 0, #[])
#guard scan (frame.setIfInBounds 0 1) == (0, 0, #[])
#guard scan (frame.setIfInBounds 1 128) == (0, 0, #[])
#guard scan (frame.setIfInBounds 2 32) == (0, 0, #[])
#guard scan (frame.setIfInBounds 3 3) == (0, 0, #[])
#guard scan (frame.setIfInBounds 6 0xffffffffffffffff) == (0, 0, #[])
#guard scan #[2, 77, 31, 1, 0, 0, 0, 1, 2, 0, 0, 0, 0] == (0, 0, #[])
#guard scan (frame.setIfInBounds 11 1) == (0, 0, #[])
#guard scan (frame.setIfInBounds 12 0xffffffffffffffff) == (0, 0, #[])
#guard scan (frame.setIfInBounds 13 18) == (0, 0, #[])
#guard scan (frame.setIfInBounds 17 8) == (0, 0, #[])
#guard scan (frame.setIfInBounds 18 4) == (0, 0, #[])
#guard scan (frame.setIfInBounds 19 0xffffffffffffffff) == (0, 0, #[])
#guard scan ((frame.setIfInBounds 19 1).push 1) == (0, 0, #[])
#guard scan (frame.extract 0 19) == (0, 0, #[])
#guard scan (frame.push 0) == (0, 0, #[])

end ParserProofs.Tests.IndependentScalarExpressionWire

end
