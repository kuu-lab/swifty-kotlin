import ParserProofs.SequenceBuilderExtensionElementTypes

namespace ParserProofs.Tests.SequenceBuilderExtensionElementTypes

open ParserProofs.SequenceBuilderExtensionElementTypes

def call : CallFacts := {
  callSyntax := .unqualified
  explicitReceiver := none
  candidate := .scopeExtension
  expressionTypeIsValid := true
  signatureHasReceiver := true
  implicitExtensionReceiver := none
  outerReceiver := none
  receiverIsSequenceScope := true
  projection := .inProjection
  projectedType := 7
}

example : projectedElementType .invariant 7 = some 7 := by rfl
example : projectedElementType .inProjection 7 = some 7 := by rfl
example : projectedElementType .outProjection 7 = some 7 := by rfl
example : projectedElementType .star 7 = none := by rfl
example : projectedElementType .none 7 = none := by rfl
example : selectElementType 10 10 call = some 7 := by decide
example : selectElementType 10 10 { call with candidate := .memberExtension } = some 7 := by decide
example : selectElementType 10 10 { call with candidate := .none } = none := by decide
example : selectElementType 10 10 { call with expressionTypeIsValid := false } = none := by decide
example : selectElementType 10 10 { call with signatureHasReceiver := false } = none := by decide
example : selectElementType 10 10 { call with receiverIsSequenceScope := false } = none := by decide
example : selectElementType 10 10 { call with projection := .star } = none := by decide
example : selectElementType 10 10 { call with projection := .none } = none := by decide
example : selectElementType 10 10 { call with callSyntax := .memberCall, explicitReceiver := some 10 } = some 7 := by decide
example : selectElementType 10 10 { call with callSyntax := .safeMemberCall, explicitReceiver := some 20 } = none := by decide
example : selectElementType 10 10 { call with implicitExtensionReceiver := some 20, outerReceiver := some 10 } = none := by decide
example : selectElementType 10 20 { call with outerReceiver := some 10 } = some 7 := by decide
example : selectElementType 10 10 { call with candidate := .memberExtension, outerReceiver := some 20 } = some 7 := by decide
example : sequenceBuilderElementTypes 10 [
    .enterLambda none,
    .call call,
    .enterLambda (some 20),
    .call call,
    .exitLambda,
    .call call,
    .exitLambda
  ] = [7, 7] := by decide

end ParserProofs.Tests.SequenceBuilderExtensionElementTypes
