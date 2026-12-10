import ParserProofs.InlineCalleeInstructionFacts

namespace ParserProofs.Tests.InlineCalleeInstructionFacts

open ParserProofs.InlineCalleeInstructionFacts

#guard (mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5, .mergeWrite 4])).contains 4
#guard !(mergeSlotExprs (scan 7 #[.mergeWrite 4, .mergeWrite 5])).contains 4
#guard (scan 7 #[.returnUnit, .returnValue, .returnIfEqual]).inlineReturnCount == 3
#guard (scan 7 #[.returnValue]).hasValueReturn
#guard (scan 7 #[.returnIfEqual]).hasReturnIfEqual
#guard (scan 7 #[.nonLocalReturn 1 7]).bodyOwnsNonLocalReturn
#guard !(scan 7 #[.nonLocalReturn 1 8, .nonLocalReturn 2 7]).bodyOwnsNonLocalReturn

end ParserProofs.Tests.InlineCalleeInstructionFacts
