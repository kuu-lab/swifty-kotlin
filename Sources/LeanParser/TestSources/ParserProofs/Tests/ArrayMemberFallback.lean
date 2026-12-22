import ParserProofs.SemaReceiverExtension

namespace ParserProofs.Tests.ArrayMemberFallback

open ParserProofs

example : isKnownArrayMemberTag 1 = true := rfl
example : isKnownArrayMemberTag 11 = true := rfl
example : isKnownArrayMemberTag 12 = false := rfl
example : arrayMemberArityIsValid 3 0 = true := rfl
example : arrayMemberArityIsValid 3 1 = false := rfl
example : arrayMemberArityIsValid 3 2 = false := rfl
example : arrayMemberArityIsValid 3 3 = false := rfl
example : arrayMemberArityIsValid 4 2 = true := rfl
example : arrayMemberArityIsValid 4 1 = false := rfl
example : arrayMemberArityIsValid 5 1 = true := rfl
example : arrayMemberArityIsValid 5 4 = true := rfl
example : arrayMemberArityIsValid 5 5 = false := rfl
example : arrayMemberReturnsCollection 1 = true := rfl
example : arrayMemberReturnsCollection 4 = true := rfl
example : arrayMemberReturnsCollection 5 = false := rfl
example : arrayMemberResultKind 1 = 7 := rfl
example : arrayMemberResultKind 2 = 8 := rfl
example : arrayMemberResultKind 3 = 6 := rfl
example : arrayMemberResultKind 7 = 1 := rfl
example : arrayMemberResultKind 8 = 5 := rfl
example : arrayMemberResultKind 9 = 2 := rfl
example : arrayMemberResultKind 11 = 4 := rfl
example : arrayMemberFallbackDecision 1 0 = ⟨1, 1, 1, 7⟩ := rfl
example : arrayMemberFallbackDecision 3 0 = ⟨1, 1, 1, 6⟩ := rfl
example : arrayMemberFallbackDecision 3 1 = ⟨1, 0, 1, 6⟩ := rfl
example : arrayMemberFallbackDecision 3 2 = ⟨1, 0, 1, 6⟩ := rfl
example : arrayMemberFallbackDecision 3 3 = ⟨1, 0, 1, 6⟩ := rfl
example : arrayMemberFallbackDecision 8 1 = ⟨1, 1, 0, 5⟩ := rfl
example : arrayMemberFallbackDecision 12 0 = ⟨0, 0, 0, 0⟩ := rfl

end ParserProofs.Tests.ArrayMemberFallback
