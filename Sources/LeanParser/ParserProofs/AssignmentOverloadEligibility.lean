import ParserProofs.CoroutineReachability

namespace ParserProofs.AssignmentOverloadEligibility

open CoroutineReachability

/-- Node 0 links to the nominal roots. Edges from registered types lead to the
    synthetic sink at node 1. A missing graph requests nominal type evidence. -/
def decideEligibility (propertyMarked hasMarkedTypes : Bool) (graph : Option Graph) : Option Bool :=
  if propertyMarked then some true
  else if !hasMarkedTypes then some false
  else graph.map fun graph => decide (1 ∈ blockOrder graph)

theorem markedProperty (hasMarkedTypes : Bool) (graph : Option Graph) :
    decideEligibility true hasMarkedTypes graph = some true := rfl

theorem noMarks (graph : Option Graph) :
    decideEligibility false false graph = some false := rfl

theorem requiresGraph : decideEligibility false true none = none := rfl

theorem markedTypeReachable (graph : Graph) :
    decideEligibility false true (some graph) = some true ↔ Reachable graph 1 := by
  simp [decideEligibility, mem_blockOrder]

example : decideEligibility false true (some #[[2], [], [3], [2]]) = some false := by native_decide

example : decideEligibility false true (some #[[2], [], [3], [2, 4], [1]]) = some true := by native_decide

example : decideEligibility false true (some #[[2], [], [3, 4], [5], [5], [1]]) = some true := by native_decide

example : decideEligibility false true (some #[[2], [], [3, 4], [5], [5], [], [1]]) = some false := by native_decide

end ParserProofs.AssignmentOverloadEligibility
