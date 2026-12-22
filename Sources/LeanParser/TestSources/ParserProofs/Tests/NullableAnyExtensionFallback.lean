import ParserProofs.NullableAnyExtensionFallback

namespace ParserProofs.Tests.NullableAnyExtensionFallback

open ParserProofs.NullableAnyExtensionFallback

example : selectResult eligibleToString = .stringResult := by decide
example : selectResult { eligibleToString with memberName := .hashCode } = .intResult := by decide
example : selectResult { eligibleToString with isClassNameReceiver := true } = .noFallback := by decide
example : selectResult { eligibleToString with safeCall := true } = .noFallback := by decide
example : selectResult { eligibleToString with hasArguments := true } = .noFallback := by decide
example : selectResult { eligibleToString with hasExplicitTypeArguments := true } = .noFallback := by decide
example : selectResult { eligibleToString with isExplicitCall := false } = .noFallback := by decide
example : selectResult { eligibleToString with hasInvisibleCandidates := true } = .noFallback := by decide
example : selectResult { eligibleToString with receiverNullable := false } = .noFallback := by decide
example : selectResult { eligibleToString with hasApplicableNullableExtension := true } = .noFallback := by decide
example : selectResult { eligibleToString with memberName := .other } = .noFallback := by decide

end ParserProofs.Tests.NullableAnyExtensionFallback
