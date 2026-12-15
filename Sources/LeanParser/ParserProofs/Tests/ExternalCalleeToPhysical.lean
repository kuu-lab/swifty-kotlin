import ParserProofs.ReflectionMetadata

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.ExternalCalleeNames.Tests

#guard effectiveEntryKey 42 99 .stringLength 1 == 99
#guard effectiveEntryKey 42 99 .stringLength 2 == 42
#guard effectiveEntryKey 42 99 .ordinary 1 == 42
#guard primitiveAlias .bitwiseAnd true == .none
#guard primitiveAlias .bitwiseAnd false == .bitwiseAnd
#guard primitiveAlias .doubleRoundToInt true == .doubleRoundToInt
#guard primitiveAlias .ordinary false == .none
#guard encodePrimitiveAlias (primitiveAlias .assertLazy false) == 9

end ParserProofs.ExternalCalleeNames.Tests
end

section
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
end
