import ParserProofs.AssignmentOverloadEligibility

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
