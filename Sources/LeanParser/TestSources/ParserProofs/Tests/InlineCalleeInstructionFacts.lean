import ParserProofs.InlineAnalysis

namespace ParserProofs.Tests.InlineCalleeInstructionFacts

open ParserProofs.InlineCalleeInstructionFacts

example : (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5, .mergeWrite 4])).contains 4 = true := by
  native_decide

example : (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5])).contains 4 = false := by
  native_decide

example : (scan 7 #[.returnUnit, .returnValue, .returnIfEqual]).inlineReturnCount = 3 := by
  decide

example : (scan 7 #[.returnValue]).hasValueReturn = true := by
  decide

example : (scan 7 #[.returnIfEqual]).hasReturnIfEqual = true := by
  decide

example : (scan 7 #[.nonLocalReturn 1 7]).bodyOwnsNonLocalReturn = true := by
  decide

example : (scan 7 #[.nonLocalReturn 1 8, .nonLocalReturn 2 7]).bodyOwnsNonLocalReturn = false := by
  decide

end ParserProofs.Tests.InlineCalleeInstructionFacts
