import ParserProofs.ComposableContext

namespace ParserProofs.Tests.ComposableContext

open ParserProofs.ComposableContext

example : evaluate #[] false false false false = ⟨false, false⟩ := by decide
example : evaluate #[] true true true false = ⟨true, true⟩ := by decide
example : evaluate #[] true false true true = ⟨true, false⟩ := by decide
example : evaluate #[composableBit] false false false false = ⟨true, false⟩ := by decide
example : evaluate #[composableBit, 0] true true true false = ⟨false, false⟩ := by decide
example : evaluate #[composableBit + disallowedBit] true true true false = ⟨false, false⟩ := by decide
example : evaluate #[inlineLambdaBit] true true false false = ⟨true, false⟩ := by decide
example : evaluate #[inlineAnonymousFunctionBit] true true false false = ⟨true, false⟩ := by decide

end ParserProofs.Tests.ComposableContext
