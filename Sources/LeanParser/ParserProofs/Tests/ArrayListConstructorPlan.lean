import ParserProofs.ArrayListConstructorPlan

namespace ParserProofs.ArrayListConstructorPlan

example : plan {
    argumentCount := 2
    signatureParameterCount := 1
    hasResolvedConstructor := true
    signatureParameterIsCollection := true
    firstArgumentIsCollection := false
    secondArgumentIsCollection := true
  } = { dropSyntheticReceiver := true, action := .collectionCopy } := by
  rfl

example : plan {
    argumentCount := 2
    signatureParameterCount := 1
    hasResolvedConstructor := true
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := true, action := .initialCapacity } := by
  rfl

example : plan {
    argumentCount := 1
    signatureParameterCount := 0
    hasResolvedConstructor := true
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := true, action := .empty } := by
  rfl

example : plan {
    argumentCount := 0
    signatureParameterCount := 0
    hasResolvedConstructor := false
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := false, action := .empty } := by
  rfl

example : plan {
    argumentCount := 1
    signatureParameterCount := 0
    hasResolvedConstructor := false
    signatureParameterIsCollection := false
    firstArgumentIsCollection := true
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := false, action := .collectionCopy } := by
  rfl

example : plan {
    argumentCount := 1
    signatureParameterCount := 1
    hasResolvedConstructor := true
    signatureParameterIsCollection := false
    firstArgumentIsCollection := false
    secondArgumentIsCollection := false
  } = { dropSyntheticReceiver := false, action := .initialCapacity } := by
  rfl

end ParserProofs.ArrayListConstructorPlan
