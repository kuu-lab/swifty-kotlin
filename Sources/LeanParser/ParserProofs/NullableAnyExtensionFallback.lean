namespace ParserProofs.NullableAnyExtensionFallback

inductive MemberName where
  | other
  | toString
  | hashCode
deriving DecidableEq, Repr

inductive Result where
  | noFallback
  | stringResult
  | intResult
deriving DecidableEq, Repr

structure Input where
  isClassNameReceiver : Bool
  safeCall : Bool
  hasArguments : Bool
  hasExplicitTypeArguments : Bool
  isExplicitCall : Bool
  hasInvisibleCandidates : Bool
  receiverNullable : Bool
  memberName : MemberName
  hasApplicableNullableExtension : Bool
deriving DecidableEq

def selectResult (input : Input) : Result :=
  if input.isClassNameReceiver
      || input.safeCall
      || input.hasArguments
      || input.hasExplicitTypeArguments
      || !input.isExplicitCall
      || input.hasInvisibleCandidates
      || !input.receiverNullable
  then
    .noFallback
  else
    match input.memberName with
    | .toString =>
        if input.hasApplicableNullableExtension then .noFallback else .stringResult
    | .hashCode =>
        if input.hasApplicableNullableExtension then .noFallback else .intResult
    | .other => .noFallback

def eligibleToString : Input where
  isClassNameReceiver := false
  safeCall := false
  hasArguments := false
  hasExplicitTypeArguments := false
  isExplicitCall := true
  hasInvisibleCandidates := false
  receiverNullable := true
  memberName := .toString
  hasApplicableNullableExtension := false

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

end ParserProofs.NullableAnyExtensionFallback
