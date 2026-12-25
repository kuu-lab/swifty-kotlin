import ParserProofs.TypeInference

section
namespace ParserProofs.Tests.IndexedLiteralExpectedType

open ParserProofs.IndexedLiteralExpectedType

-- Contextual adaptation: a bare or signed literal index narrows to the sole
-- eligible candidate's non-Int integer primitive parameter type.

example : contextualExpectedType true 0 [⟨true, 1, some .long⟩] = some .long := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .uint⟩] = some .uint := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .ulong⟩] = some .ulong := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .byte⟩] = some .byte := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .short⟩] = some .short := by decide

-- A multi-parameter get/set signature adapts the literal at each in-range position.
example : contextualExpectedType true 1 [⟨true, 2, some .long⟩] = some .long := by decide

-- Int, floating, boolean, char, and the narrow unsigned kinds never steer the adaptation.
example : contextualExpectedType true 0 [⟨true, 1, some .int⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .ubyte⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .ushort⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .float⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .double⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .boolean⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .char⟩] = none := by decide

-- A non-literal index never adapts.
example : contextualExpectedType false 0 [⟨true, 1, some .long⟩] = none := by decide

-- Zero or several eligible candidates leave the literal at its default type.
example : contextualExpectedType true 0 [] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .long⟩, ⟨true, 1, some .long⟩] = none := by decide
example : contextualExpectedType true 0 [⟨true, 1, some .long⟩, ⟨true, 1, some .byte⟩] = none := by decide

-- Candidates without a signature or with too few parameters are not eligible.
example : contextualExpectedType true 0 [⟨false, 1, some .long⟩, ⟨true, 1, some .long⟩] = some .long := by decide
example : contextualExpectedType true 1 [⟨true, 1, some .long⟩] = none := by decide
example : contextualExpectedType true 0 [⟨false, 0, none⟩] = none := by decide

-- A non-primitive parameter type never adapts even when unique.
example : contextualExpectedType true 0 [⟨true, 1, none⟩] = none := by decide

-- Unchecked view adaptation: byte, short, int, and long source elements narrow the literal.

example : uncheckedViewExpectedType ⟨true, true, true, true, some .byte, true, true⟩ = some .byte := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .short, true, true⟩ = some .short := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .int, true, true⟩ = some .int := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .long, true, true⟩ = some .long := by decide

-- Floating, unsigned, boolean, and char source elements never narrow through the view.
example : uncheckedViewExpectedType ⟨true, true, true, true, some .float, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .double, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .uint, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .ulong, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .boolean, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .char, true, true⟩ = none := by decide

-- Every failed gate suppresses the adaptation.
example : uncheckedViewExpectedType ⟨false, true, true, true, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, false, true, true, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, false, true, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, false, some .long, true, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .long, false, true⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, some .long, true, false⟩ = none := by decide
example : uncheckedViewExpectedType ⟨true, true, true, true, none, true, true⟩ = none := by decide

end ParserProofs.Tests.IndexedLiteralExpectedType

end

section
namespace ParserProofs.Tests.InferredFunctionReturns

open ParserProofs.InferredFunctionReturns

#guard chooseStart ⟨true, false, false, false⟩ == .eager
#guard chooseStart ⟨true, false, false, true⟩ == .eager
#guard chooseStart ⟨false, false, false, false⟩ == .skip
#guard chooseStart ⟨true, true, false, false⟩ == .skip
#guard chooseStart ⟨true, false, true, false⟩ == .skip

#guard chooseProbe ⟨false, false⟩ == .keep
#guard chooseProbe ⟨true, false⟩ == .rollback
#guard chooseProbe ⟨true, true⟩ == .keep

#guard chooseRecursion ⟨false, false, false⟩ == .inactive
#guard chooseRecursion ⟨true, false, false⟩ == .inactive
#guard chooseRecursion ⟨true, true, false⟩ == .deferAndDiagnose
#guard chooseRecursion ⟨true, true, true⟩ == .deferOnly

end ParserProofs.Tests.InferredFunctionReturns

end
