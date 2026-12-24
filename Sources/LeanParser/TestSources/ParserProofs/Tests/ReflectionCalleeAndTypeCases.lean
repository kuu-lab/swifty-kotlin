import ParserProofs.ReflectionMetadata
import ParserProofs.Runtime.ReflectionMetadataRuntime
import ParserProofs.ReflectionTypePlanning

section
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

end

section
set_option warningAsError true

namespace ParserProofs.Tests.ExternalCalleeWordPlan

open ParserProofs.Runtime.ExternalCalleeNamesFFI

#guard (run ⟨#[]⟩).valid && (run ⟨#[]⟩).pairs.isEmpty
#guard !(run ⟨#[7]⟩).valid
#guard !(run ⟨#[7, 0, 1, 8, 0]⟩).valid
#guard (run ⟨#[7, 0, 3, 7, 0, 2, 7, 0, 5]⟩).pairs == #[7, 5]
#guard (run ⟨#[7, 1, 1, 8, 1, 1]⟩).pairs == #[0, 1]
#guard (run ⟨#[7, 1, 2]⟩).pairs == #[7, 2]
#guard (run ⟨#[7, 18446744073709551615, 1]⟩).pairs == #[7, 1]
#guard (run ⟨#[18446744073709551615, 0, 18446744073709551615]⟩).pairs ==
  #[18446744073709551615, 18446744073709551615]

end ParserProofs.Tests.ExternalCalleeWordPlan

end

section

/-! ## LocalKClassCastName -/

namespace ParserProofs.Tests.LocalKClassCastName

open ParserProofs.LocalKClassCastName

private def target : Declaration := ⟨30, -1, ⟨1, 8, 10⟩, false, true⟩

private def owner (id start finish : Int) (file : Int := 1) (parent : Int := -1) : Declaration :=
  ⟨id, parent, ⟨file, start, finish⟩, true, false⟩

private def sibling (id start finish : Int) (file : Int := 1) : Declaration :=
  ⟨id, -1, ⟨file, start, finish⟩, false, true⟩

example : plan target [owner 1 0 25, owner 5 3 20, owner 4 3 20, owner 2 8 10 2,
    owner 3 8 10 1 30, target] = some (4, 1) := by decide

example : plan target [owner 4 3 20, owner 5 3 20] = some (4, 1) := by decide

example : plan target [owner 4 3 20, sibling 10 3 8, sibling 11 8 9, sibling 12 9 10,
    sibling 13 3 8 2, sibling 14 1 6, sibling 15 4 21, target] = some (4, 2) := by decide

example : plan target [owner 4 3 20 2] = none := by decide

example : plan { target with anonymous := false } [owner 4 3 20, sibling 10 3 8]
    = some (4, 0) := by decide

example : render ["sample", "外側", "inner"] "地元" 0 = some "sample.外側.inner$地元" := by decide

example : render ["owner"] "anonymous" 12 = some "owner$12" := by decide

example : render [""] "Local" 0 = none := by decide

end ParserProofs.Tests.LocalKClassCastName

end
