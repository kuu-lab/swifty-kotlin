import ParserProofs.AnnotatedFunctionType

namespace ParserProofs.Tests.AnnotatedFunctionType

open ParserProofs.AnnotatedFunctionType

example : decide false .absent .other 0 = .unchanged := rfl
example : decide true .missing .functionType 0 = .missingContextCount := rfl
example : decide true .invalid (.functionN 1) 2 = .invalidContextCount := rfl
example : decide true (.count 4) .functionType 0 = .unchanged := rfl
example : decide true (.count 0) .other 0 = .requiresFunctionN true := rfl
example : decide true .absent .negativeArity 0 = .contextCountExceedsArity := rfl
example : decide true (.count 3) (.functionN 2) 1 = .contextCountExceedsArity := rfl
example : decide true (.count 2) (.functionN 2) 2 = .wrongArgumentCount true := rfl
example : decide true (.count 2) (.functionN 2) 3 = .missingReceiver := rfl
example : decide true .absent (.functionN 0) 1 = .extensionOnFunctionZero := rfl
example : decide true (.count 0) (.functionN 0) 1 = .missingReceiver := rfl
example : decide false (.count 2) (.functionN 2) 3 = .normalize ⟨2, none, 2, 2⟩ := rfl
example : decide true (.count 2) (.functionN 4) 5 = .normalize ⟨2, some 2, 3, 4⟩ := rfl
example : decide true .absent (.functionN 9223372036854775807) 1 = .wrongArgumentCount false := rfl
example : decide false (.count 9223372036854775807) (.functionN 1) 2 =
    .contextCountExceedsArity := rfl

end ParserProofs.Tests.AnnotatedFunctionType
