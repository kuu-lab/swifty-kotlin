import ParserProofs.NullableAnyExtensionFallback

namespace ParserProofs.Runtime.NullableAnyExtensionFallback

structure DecisionInput where
  isClassNameReceiver : UInt8
  safeCall : UInt8
  hasArguments : UInt8
  hasExplicitTypeArguments : UInt8
  isExplicitCall : UInt8
  hasInvisibleCandidates : UInt8
  receiverNullable : UInt8
  memberNameTag : UInt8
  hasApplicableNullableExtension : UInt8

structure DecisionResult where
  tag : UInt8

def memberNameFromTag (tag : UInt8) : ParserProofs.NullableAnyExtensionFallback.MemberName :=
  if tag == 1 then .toString else if tag == 2 then .hashCode else .other

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let result := ParserProofs.NullableAnyExtensionFallback.selectResult {
    isClassNameReceiver := input.isClassNameReceiver != 0
    safeCall := input.safeCall != 0
    hasArguments := input.hasArguments != 0
    hasExplicitTypeArguments := input.hasExplicitTypeArguments != 0
    isExplicitCall := input.isExplicitCall != 0
    hasInvisibleCandidates := input.hasInvisibleCandidates != 0
    receiverNullable := input.receiverNullable != 0
    memberName := memberNameFromTag input.memberNameTag
    hasApplicableNullableExtension := input.hasApplicableNullableExtension != 0
  }
  match result with
  | .noFallback => ⟨0⟩
  | .stringResult => ⟨1⟩
  | .intResult => ⟨2⟩

end ParserProofs.Runtime.NullableAnyExtensionFallback
