import ParserProofs.Sequence

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
namespace ParserProofs.SequenceTerminalPlan.Tests

open ParserProofs.SequenceTerminalPlan

def input (name : String) (receiver : ReceiverRepresentation) (argumentCount : Nat) : Input :=
  { names := asciiBytes name ++ [0]
    hasResolvedSymbol := false
    isFunctionSymbol := false
    sourceBackedSymbol := false
    hasReceiver := true
    receiver := receiver
    argumentCount := argumentCount }

example : (decide (input "first" .runtimeBox 1)).terminal = some .first := by rfl
example : (decide (input "firstOrNull" .runtimeBox 1)).terminal = some .firstOrNull := by rfl
example : (decide (input "last" .runtimeBox 1)).terminal = some .last := by rfl
example : (decide (input "lastOrNull" .runtimeBox 1)).terminal = some .lastOrNull := by rfl
example : (decide (input "single" .runtimeBox 1)).terminal = some .single := by rfl
example : (decide (input "singleOrNull" .runtimeBox 1)).terminal = some .singleOrNull := by rfl
example : (decide (input "count" .runtimeBox 1)).terminal = some .count := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "kotlin.sequences.first"
      hasResolvedSymbol := true
      isFunctionSymbol := true } = some .first := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "other.package.first"
      hasResolvedSymbol := true
      isFunctionSymbol := true } = none := by rfl

example :
    terminalForInput { (input "first" .runtimeBox 1) with
      names := asciiBytes "first" ++ [0] ++ asciiBytes "kotlin.sequences.first"
      hasResolvedSymbol := true
      isFunctionSymbol := false } = none := by rfl

example :
    (decide { (input "single" .runtimeBox 1) with argumentCount := 2 }) =
      ⟨.keepSourceImplementation, some .single⟩ := by rfl

example :
    (decide { (input "singleOrNull" .runtimeBox 1) with argumentCount := 2 }) =
      ⟨.keepSourceImplementation, some .singleOrNull⟩ := by rfl

example :
    (decide { (input "first" .sourceObject 1) with sourceBackedSymbol := true }) =
      ⟨.preserveSourceCall, none⟩ := by rfl

example :
    (decide { (input "last" .unknown 1) with sourceBackedSymbol := true }) =
      ⟨.preserveSourceCall, none⟩ := by rfl

end ParserProofs.SequenceTerminalPlan.Tests
end
