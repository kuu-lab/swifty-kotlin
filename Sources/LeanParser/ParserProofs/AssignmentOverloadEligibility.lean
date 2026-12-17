import ParserProofs.CoroutineGC

namespace ParserProofs.AssignmentOverloadEligibility

open CoroutineReachability

inductive Gate where
  | reject | eligible | needsGraph
  deriving DecidableEq

def checkProperty (markedProperties : Array UInt64) (targetProperty : UInt64)
    (hasMarkedTypes : Bool) : Gate :=
  if targetProperty ∈ markedProperties then .eligible
  else if hasMarkedTypes then .needsGraph
  else .reject

theorem markedProperty (markedProperties : Array UInt64) (targetProperty : UInt64)
    (hasMarkedTypes : Bool) (marked : targetProperty ∈ markedProperties) :
    checkProperty markedProperties targetProperty hasMarkedTypes = .eligible := by
  simp [checkProperty, marked]

theorem noMarks (targetProperty : UInt64) : checkProperty #[] targetProperty false = .reject := by
  simp [checkProperty]

theorem requiresGraph (markedProperties : Array UInt64) (targetProperty : UInt64)
    (unmarked : targetProperty ∉ markedProperties) :
    checkProperty markedProperties targetProperty true = .needsGraph := by
  simp [checkProperty, unmarked]

/-- Node 0 links to the nominal roots. Edges from registered types lead to
    the synthetic sink at node 1. -/
def hasReachableMark (graph : Graph) : Bool :=
  1 ∈ blockOrder graph

theorem markedTypeReachable (graph : Graph) : hasReachableMark graph = true ↔ Reachable graph 1 := by
  simp [hasReachableMark, mem_blockOrder]

example : hasReachableMark #[[2], [], [3], [2]] = false := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

example : hasReachableMark #[[2], [], [3], [2, 4], [1]] = true := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

example : hasReachableMark #[[2], [], [3, 4], [5], [5], [1]] = true := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

example : hasReachableMark #[[2], [], [3, 4], [5], [5], [], [1]] = false := by
  simp [hasReachableMark, blockOrder, reachableMask, initial, visit, successors]

end ParserProofs.AssignmentOverloadEligibility
