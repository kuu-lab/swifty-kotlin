import ParserProofs.ImplicitReceiverNullability

namespace ParserProofs.Tests.ImplicitReceiverNullability

open ParserProofs.ImplicitReceiverNullability

private def compatFacts : CompatFacts := {
  callSiteNullability := .nullable
  subtypeMatch := false
  declaredIsTypeParam := false
  boundsExhausted := false
  boundNullability := .nonNull
}

private def unsafeFacts : UnsafeFacts := {
  supplyingNullability := .nullable
  hasSignature := true
  hasDeclaredReceiver := true
  compatible := false
  isMemberExtension := false
  hasName := true
  nameClass := .other
  argCount := 0
}

-- A non-null or platform call-site receiver is compatible before the
-- subtype oracle ever runs.
example : compatActionAtStage .initial { compatFacts with callSiteNullability := .nonNull } = .compatible := by native_decide
example : compatActionAtStage .initial { compatFacts with callSiteNullability := .platformType } = .compatible := by native_decide

-- The oracle chain preserves the production short-circuit order.
example : compatActionAtStage .initial compatFacts = .needSubtype := by native_decide
example : compatActionAtStage .subtype { compatFacts with subtypeMatch := true } = .compatible := by native_decide
example : compatActionAtStage .subtype compatFacts = .needTypeParamShape := by native_decide
example : compatActionAtStage .typeParamShape compatFacts = .incompatible := by native_decide
example : compatActionAtStage .typeParamShape { compatFacts with declaredIsTypeParam := true } = .needBoundNullability := by native_decide

-- Empty bounds: the stream is exhausted on the first request, and the
-- type parameter accepts the nullable receiver.
example : compatActionAtStage .bounds { compatFacts with declaredIsTypeParam := true, boundsExhausted := true } = .compatible := by native_decide

-- A nullable or platform bound accepts the nullable receiver and the
-- stream continues; a non-null bound short-circuits to incompatible.
example : compatActionAtStage .bounds { compatFacts with boundNullability := .nullable } = .needBoundNullability := by native_decide
example : compatActionAtStage .bounds { compatFacts with boundNullability := .platformType } = .needBoundNullability := by native_decide
example : compatActionAtStage .bounds compatFacts = .incompatible := by native_decide

-- The cheap guards keep non-nullable receivers and non-extension
-- candidates safe without the compatibility oracle.
example : unsafeActionAtStage .initial { unsafeFacts with supplyingNullability := .nonNull } = .safe := by native_decide
example : unsafeActionAtStage .initial { unsafeFacts with supplyingNullability := .platformType } = .safe := by native_decide
example : unsafeActionAtStage .initial { unsafeFacts with hasSignature := false } = .needSignature := by native_decide
example : unsafeActionAtStage .initial unsafeFacts = .needSignature := by native_decide
example : unsafeActionAtStage .afterSignature { unsafeFacts with hasSignature := false } = .safe := by native_decide
example : unsafeActionAtStage .afterSignature { unsafeFacts with hasDeclaredReceiver := false } = .safe := by native_decide
example : unsafeActionAtStage .afterSignature unsafeFacts = .needCompatibility := by native_decide

-- After compatibility: a compatible receiver is safe; member extensions
-- and nameless candidates are unsafe.
example : unsafeActionAtStage .afterCompat { unsafeFacts with compatible := true } = .safe := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with isMemberExtension := true } = .unsafeCall := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with hasName := false } = .unsafeCall := by native_decide

-- The `Any` member arity exceptions: exact-shape `toString`, `hashCode`
-- and `equals` calls stay safe on the nullable receiver.
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .toString, argCount := 0 } = .safe := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .hashCode, argCount := 0 } = .safe := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .equals, argCount := 1 } = .safe := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .toString, argCount := 1 } = .unsafeCall := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .hashCode, argCount := 2 } = .unsafeCall := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .equals, argCount := 0 } = .unsafeCall := by native_decide
example : unsafeActionAtStage .afterCompat { unsafeFacts with nameClass := .equals, argCount := 2 } = .unsafeCall := by native_decide
example : unsafeActionAtStage .afterCompat unsafeFacts = .unsafeCall := by native_decide

end ParserProofs.Tests.ImplicitReceiverNullability
