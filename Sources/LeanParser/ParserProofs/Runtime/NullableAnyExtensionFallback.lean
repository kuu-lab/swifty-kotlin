import ParserProofs.NullableAnyExtensionFallback

namespace ParserProofs.Runtime.NullableAnyExtensionFallback

structure DecisionInput where
  isClassNameReceiver : Bool
  safeCall : Bool
  hasArguments : Bool
  hasExplicitTypeArguments : Bool
  isExplicitCall : Bool
  hasInvisibleCandidates : Bool
  receiverNullable : Bool
  memberName : ParserProofs.NullableAnyExtensionFallback.MemberName
  hasApplicableNullableExtension : Bool

structure DecisionResult where
  result : ParserProofs.NullableAnyExtensionFallback.Result

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.NullableAnyExtensionFallback.selectResult {
    isClassNameReceiver := input.isClassNameReceiver
    safeCall := input.safeCall
    hasArguments := input.hasArguments
    hasExplicitTypeArguments := input.hasExplicitTypeArguments
    isExplicitCall := input.isExplicitCall
    hasInvisibleCandidates := input.hasInvisibleCandidates
    receiverNullable := input.receiverNullable
    memberName := input.memberName
    hasApplicableNullableExtension := input.hasApplicableNullableExtension
  }⟩

end ParserProofs.Runtime.NullableAnyExtensionFallback
