import ParserProofs.WhenExpressionPlans

namespace ParserProofs.Tests.WhenBranchMerge

example : ParserProofs.initializationBranchMask true [true, false, true] = [true, false, true] := by
  decide

example : ParserProofs.initializationBranchMask false [true, false] = [false, false] := by
  decide

example : ParserProofs.includesIncomingState true = false := by
  decide

example : ParserProofs.resultIsUnit false true = true := by
  decide

example : ParserProofs.resultIsUnit true true = false := by
  decide

example : ParserProofs.localInitializedAtJoin true [true, false, true] [true, false, true] = true := by
  decide

example : ParserProofs.localInitializedAtJoin true [true, false, true] [true, false, false] = false := by
  decide

end ParserProofs.Tests.WhenBranchMerge
