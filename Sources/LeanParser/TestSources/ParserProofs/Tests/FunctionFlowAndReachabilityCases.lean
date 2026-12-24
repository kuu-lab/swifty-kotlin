import ParserProofs.Runtime.LocalFunctionFlowFacts
import ParserProofs.TopLevelFunctionReachability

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

-- An isolated mutually recursive cycle remains omitted.
example : tlrOmittedPositions 6 [0] units = [2, 3, 4, 5, 6] := by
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
