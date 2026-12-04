import ParserProofs.ErasedBridgeChecks

namespace ParserProofs.Tests.ErasedBridgeChecks

open ParserProofs.ErasedBridgeChecks

example : acceptsNull [⟨1, true, false, 10, some 2⟩, ⟨2, false, false, 0, none⟩] 1 = false := by native_decide
example : barrierCheckType [⟨1, true, false, 10, some 2⟩, ⟨2, false, false, 0, none⟩] 1 = some 2 := by native_decide
example : acceptsNull [⟨1, true, false, 10, some 2⟩, ⟨2, true, true, 11, some 3⟩, ⟨3, false, false, 0, none⟩] 1 = true := by native_decide
example : barrierCheckType [⟨1, true, false, 10, some 2⟩, ⟨2, true, true, 11, some 3⟩, ⟨3, false, false, 0, none⟩] 1 = some 3 := by native_decide
example : acceptsNull [⟨1, true, false, 10, some 1⟩] 1 = true ∧ barrierCheckType [⟨1, true, false, 10, some 1⟩] 1 = none := by native_decide

end ParserProofs.Tests.ErasedBridgeChecks
