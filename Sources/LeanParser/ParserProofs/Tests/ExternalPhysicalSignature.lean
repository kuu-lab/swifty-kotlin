import ParserProofs.ExternalPhysicalSignature

namespace ParserProofs.Tests.ExternalPhysicalSignature

open ParserProofs.ExternalPhysicalSignature

def sampleInput : SignatureInput := {
  parameters := [
    { logicalStringAggregate := true, isVararg := false, abiKind := .handle },
    { logicalStringAggregate := false, isVararg := true, abiKind := .other },
    { logicalStringAggregate := true, isVararg := false, abiKind := .other }
  ],
  hasRuntimeSpec := true,
  abiParameterCountMatches := true,
  isRawNumericComparisonHelper := false,
  appendThrownChannel := true,
  returnConversionLogicalStringAggregate := true,
  returnFallbackLogicalStringAggregate := true,
  returnABIKind := .handle
}

example : physicalParameters sampleInput = [.word, .word, .stringAggregate, .outPointer] := rfl
example : physicalReturn sampleInput = .word := rfl
example : (physicalParameters sampleInput).length = sampleInput.parameters.length + 1 := rfl
example : (physicalParameters sampleInput).take sampleInput.parameters.length = [.word, .word, .stringAggregate] := rfl

end ParserProofs.Tests.ExternalPhysicalSignature
