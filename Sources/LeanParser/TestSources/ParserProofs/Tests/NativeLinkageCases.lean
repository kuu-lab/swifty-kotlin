import BackendProofs.NativeObjectEmissionPlans
import Std.Data.HashSet
import ParserProofs.Runtime.NativeLinkerRuntime
import ParserProofs.NativeLinker
import ParserProofs.Runtime.ReflectionMetadataRuntime

section

/- Original module: NativeDirectCallSymbolSelection. -/

set_option warningAsError true

namespace ParserProofs.Tests.NativeDirectCallSymbolSelection

open ParserProofs.NativeDirectCallSymbolSelection

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := false, normalizedSymbol := false }

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := false,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := true, normalizedSymbol := true }

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := true,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := true, normalizedSymbol := true }

#guard run {
  isRuntimeName := false,
  hasValidSymbol := true,
  symbolNameMatchesCallee := true,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := true,
  isSequenceBuilderRuntimeCall := false
} == { calleeNamesSymbol := true, normalizedSymbol := false }

#guard run {
  isRuntimeName := true,
  hasValidSymbol := true,
  symbolNameMatchesCallee := false,
  functionLinkNameMatchesCallee := false,
  internalLookupMatchesSymbol := false,
  calleeHasRealTarget := true,
  isFunctionValueInvoke := false,
  isSequenceBuilderRuntimeCall := true
} == { calleeNamesSymbol := false, normalizedSymbol := false }

end ParserProofs.Tests.NativeDirectCallSymbolSelection

end

section

/- Original module: NativeSourceLocationPlan. -/

open ParserProofs.NativeSourceLocationPlan

private def functionPosition : SourcePosition := ⟨1, 20⟩
private def firstInstructionPosition : SourcePosition := ⟨2, 4⟩

example :
    let input : Input := {
      bodyCount := 1
      sourceManagerAvailable := true
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [1, 2]
    }
    let result := plan input
    result.functionPosition = .function ∧ result.functionFile = .function ∧
      result.instructions[0]!.debugPosition = .instruction ∧
      result.instructions[0]!.localVariablePosition = .instruction ∧
      result.instructions[0]!.runtimeStackTracePosition = .instruction ∧
      result.instructions[0]!.localVariableFile = .instruction := by
  native_decide

example :
    let input : Input := {
      bodyCount := 2
      sourceManagerAvailable := true
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [1, 2]
    }
    let result := plan input
    result.instructions[0]!.debugPosition = .function ∧
      result.instructions[0]!.localVariablePosition = .function ∧
      result.instructions[0]!.runtimeStackTracePosition = .none ∧
      result.instructions[0]!.localVariableFile = .defaultFile := by
  native_decide

example :
    let input : Input := {
      bodyCount := 1
      sourceManagerAvailable := false
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [1, 2]
    }
    let result := plan input
    result.functionPosition = .none ∧ result.functionFile = .defaultFile ∧
      result.instructions[0]!.debugPosition = .none ∧
      result.instructions[0]!.localVariablePosition = .none ∧
      result.instructions[0]!.runtimeStackTracePosition = .none ∧
      result.instructions[0]!.localVariableFile = .instruction := by
  native_decide

example :
    let input : Input := {
      bodyCount := 1
      sourceManagerAvailable := true
      functionRange := some functionPosition
      instructionRanges := #[some firstInstructionPosition]
      debugFileIDs := Std.HashSet.ofList [2]
    }
    let result := plan input
    result.functionFile = .defaultFile ∧
      result.instructions[0]!.localVariableFile = .instruction := by
  native_decide

end

section

/- Original module: NativeLinkerWordPlanCases. -/

section
set_option warningAsError true

namespace ParserProofs.Tests.NativeAssignmentTargetsWordPlan

open ParserProofs.Runtime.NativeAssignmentTargetsFFI

private def noneTarget : UInt64 := 18446744073709551615

#guard (run ⟨#[0]⟩).targets == #[0, 0]
#guard (run ⟨#[3, 2, 4, 4, 4, noneTarget, 4294967295, 3, 4, noneTarget]⟩).targets ==
  #[3, 2, 4, 4, 1, 4294967295, 1, 4, 2, 4, 4294967295]
#guard (run ⟨#[1, 0, noneTarget, noneTarget]⟩).targets == #[1, 0, 0]
#guard (run ⟨#[1, 2, noneTarget, 7]⟩).targets == #[1, 1, 7, 1, 7]
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[1, 2, 4]⟩).valid
#guard !(run ⟨#[1, 2, 4294967296, noneTarget]⟩).valid
#guard !(run ⟨#[1, 1, noneTarget, noneTarget]⟩).valid
#guard !(run ⟨#[1, 3, 2, 4]⟩).valid
#guard !(run ⟨#[1, 0, 2, noneTarget]⟩).valid
#guard !(run ⟨#[1, 5, noneTarget, noneTarget]⟩).valid

end ParserProofs.Tests.NativeAssignmentTargetsWordPlan

end

section
set_option warningAsError true

namespace ParserProofs.Tests.NativeCFunctionSymbolWordPlan

open ParserProofs.Runtime

private def bytes (value : String) : Array UInt64 :=
  value.toUTF8.data.map UInt8.toUInt64

#guard (NativeJvmName.run ⟨#[]⟩).valid && (NativeJvmName.run ⟨#[]⟩).bytes.isEmpty
#guard (NativeJvmName.run ⟨#[0, 2, 34, 34, 3, 34, 120, 34, 1, 121]⟩).bytes == #[120]
#guard (NativeJvmName.run ⟨#[1, 376]⟩).bytes == #[120]
#guard !(NativeJvmName.run ⟨#[2, 65]⟩).valid
#guard !(NativeCFunctionSymbol.run ⟨#[]⟩).valid
#guard !(NativeCFunctionSymbol.run ⟨#[0, 0, 0]⟩).valid
#guard !(NativeCFunctionSymbol.run ⟨#[0, 0, 0, 0, 2, 65]⟩).valid
#guard (NativeCFunctionSymbol.run ⟨#[2147483648, 0, 0, 0, 2, 195, 169]⟩).bytes ==
  bytes "kk_fn___s2147483648__2xc3a9"
#guard (NativeCFunctionSymbol.run ⟨#[4294967295, 0, 0, 0]⟩).bytes == bytes "kk_fn___s1__"

end ParserProofs.Tests.NativeCFunctionSymbolWordPlan

end

section
set_option warningAsError true

namespace ParserProofs.Tests.NativeVTableRootABIWordPlan

open ParserProofs.Runtime.NativeVTableRootABIFFI

#guard (run ⟨#[0, 0]⟩).valid && (run ⟨#[0, 0]⟩).selection == 0
#guard (run ⟨#[2, 3, 2, 1, 30, 1, 2, 3, 1, 1, 2, 0, 99, 1]⟩).selection == 2
#guard (run ⟨#[2, 3, 2, 3, 1, 1, 2, 3, 2, 1, 2, 3, 2, 1]⟩).selection == 2
#guard (run ⟨#[2, 2, 3, 2, 1, 1, 2, 3, 2, 0]⟩).selection == 0
#guard (run ⟨#[2, 2, 2, 3, 4294967295, 1, 2, 3, 18446744073709551615, 1]⟩).selection == 2
#guard !(run ⟨#[]⟩).valid
#guard !(run ⟨#[2, 1, 2, 3, 1]⟩).valid
#guard !(run ⟨#[2, 1, 2, 3, 1, 2]⟩).valid
#guard !(run ⟨#[2, 18446744073709551615]⟩).valid

end ParserProofs.Tests.NativeVTableRootABIWordPlan

end

end

section

/- Original module: NativeLinkerCases. -/

section

/-! ## LayoutKeySlots -/

namespace ParserProofs.Tests.LayoutKeySlots

open ParserProofs.LayoutKeySlots

private def inputOf (text : String) : ParserProofs.JSONRPCFrame.ByteInput :=
  let bytes := text.toUTF8
  ⟨bytes.size, fun index => bytes[index]!⟩

private def parse (text : String) (separator : UInt8 := 0x2C) : KeySlotPlan :=
  parseKeySlots (inputOf text) separator

example : parse "" = ⟨[], []⟩ := by decide
example : parse "a@1" = ⟨[⟨0, 1, false, 1⟩], []⟩ := by decide
example : parse "a@1,b@2" = ⟨[⟨0, 1, false, 1⟩, ⟨4, 5, false, 2⟩], []⟩ := by decide
example : parse "a@x@3" = ⟨[⟨0, 3, false, 3⟩], []⟩ := by decide
example : parse "a@-2" = ⟨[⟨0, 1, true, 2⟩], []⟩ := by decide
example : parse "a@+2" = ⟨[⟨0, 1, false, 2⟩], []⟩ := by decide
example : parse "a@-0" = ⟨[⟨0, 1, false, 0⟩], []⟩ := by decide
example : parse "a@9223372036854775807" = ⟨[⟨0, 1, false, 9223372036854775807⟩], []⟩ := by decide
example : parse "a@-9223372036854775808" = ⟨[⟨0, 1, true, 9223372036854775808⟩], []⟩ := by decide
example : parse "a@9223372036854775808" = ⟨[], [⟨0, 21, .integerConversion⟩]⟩ := by decide
example : parse "@1" = ⟨[], [⟨0, 2, .emptyKey⟩]⟩ := by decide
example : parse "@x" = ⟨[], [⟨0, 2, .integerConversion⟩]⟩ := by decide
example : parse "a@" = ⟨[], [⟨0, 2, .trailingAt⟩]⟩ := by decide
example : parse "a" = ⟨[], [⟨0, 1, .missingAt⟩]⟩ := by decide
example : parse "bad,a@2" = ⟨[⟨4, 5, false, 2⟩], [⟨0, 3, .missingAt⟩]⟩ := by decide
example : parse ",a@2,," = ⟨[⟨1, 2, false, 2⟩], []⟩ := by decide
example : parse " a@2\t" = ⟨[⟨1, 2, false, 2⟩], []⟩ := by decide
example : parse "a@1|b@2" (separator := 0x7C) = ⟨[⟨0, 1, false, 1⟩, ⟨4, 5, false, 2⟩], []⟩ := by decide

theorem valid_order_and_recovery_instance :
    parse "bad,a@-2,b@x,c@3" =
      ⟨[⟨4, 5, true, 2⟩, ⟨13, 14, false, 3⟩],
        [⟨0, 3, .missingAt⟩, ⟨9, 12, .integerConversion⟩]⟩ := by
  decide

end ParserProofs.Tests.LayoutKeySlots

end

section

/-! ## LinkPhaseObjectSelection -/

set_option warningAsError true

namespace ParserProofs.Tests.LinkPhaseObjectSelection

open ParserProofs.LinkPhaseObjectSelection

def matchingInput : Input := {
  manifestObjectsPresent := true
  manifestFormatVersion := some 2
  libraryKind := some (units "stdlib")
  stdlibManifestHash := some (units "stdlib-hash")
  expectedStdlibManifestHash := some (units "stdlib-hash")
  compilerVersion := some (units "compiler")
  expectedCompilerVersion := some (units "compiler")
  prelinkedCompilerVersion := some (units "compiler")
  prelinkedFormatVersion := some 1
  prelinkedObjectIncludesRuntime := true
  prelinkedObjectIsUsable := true
  prelinkedRuntimeFingerprint := some (units "runtime")
  expectedRuntimeFingerprint := some (units "runtime")
  prelinkedLinkPlanKey := some (units "link-plan")
  expectedLinkPlanKey := some (units "link-plan")
  manifestTarget := some (units "arm64-apple-macosx")
  expectedTarget := some (units "arm64-apple-macosx")
  manifestObjectCount := 1
  directoryObjectCount := 1
}

theorem matching_metadata_selects_prelinked_runtime :
    selectSource matchingInput = .prelinkedRuntime := by
  decide

theorem manifest_version_mismatch_uses_manifest_objects :
    selectSource { matchingInput with manifestFormatVersion := some 1 } = .manifestObjects := by
  decide

theorem manifest_hash_mismatch_uses_manifest_objects :
    selectSource { matchingInput with stdlibManifestHash := some (units "stale") } = .manifestObjects := by
  decide

theorem compiler_version_mismatch_uses_manifest_objects :
    selectSource { matchingInput with compilerVersion := some (units "stale") } = .manifestObjects := by
  decide

theorem prelinked_compiler_version_mismatch_uses_manifest_objects :
    selectSource { matchingInput with prelinkedCompilerVersion := some (units "stale") } = .manifestObjects := by
  decide

theorem prelinked_format_version_mismatch_uses_manifest_objects :
    selectSource { matchingInput with prelinkedFormatVersion := some 2 } = .manifestObjects := by
  decide

theorem runtime_fingerprint_mismatch_uses_manifest_objects :
    selectSource { matchingInput with prelinkedRuntimeFingerprint := some (units "stale") } = .manifestObjects := by
  decide

theorem missing_runtime_fingerprint_uses_manifest_objects :
    selectSource { matchingInput with prelinkedRuntimeFingerprint := none } = .manifestObjects := by
  decide

theorem missing_target_uses_manifest_objects :
    selectSource { matchingInput with manifestTarget := none } = .manifestObjects := by
  decide

theorem target_mismatch_uses_manifest_objects :
    selectSource { matchingInput with manifestTarget := some (units "x86_64-apple-macosx") } = .manifestObjects := by
  decide

theorem missing_link_plan_key_uses_manifest_objects :
    selectSource { matchingInput with prelinkedLinkPlanKey := none } = .manifestObjects := by
  decide

theorem link_plan_key_mismatch_uses_manifest_objects :
    selectSource { matchingInput with prelinkedLinkPlanKey := some (units "stale") } = .manifestObjects := by
  decide

theorem unavailable_prelinked_file_uses_manifest_objects :
    selectSource { matchingInput with prelinkedObjectIsUsable := false } = .manifestObjects := by
  decide

theorem unavailable_manifest_objects_use_directory_fallback :
    selectSource { matchingInput with
      prelinkedObjectIsUsable := false
      manifestObjectCount := 0
    } = .directoryObjects := by
  decide

theorem empty_candidates_select_none :
    selectSource { matchingInput with
      prelinkedObjectIsUsable := false
      manifestObjectCount := 0
      directoryObjectCount := 0
    } = .none := by
  decide

end ParserProofs.Tests.LinkPhaseObjectSelection

end

section

/-! ## NativeVTableRootABI -/

namespace ParserProofs.NativeVTableRootABI.Tests

open ParserProofs.NativeVTableRootABI

private def candidate (slot distance symbol : Nat) (hasABI : Bool := true) : Candidate :=
  ⟨slot, some distance, symbol, hasABI⟩

theorem fartherNominalDeclarationWins :
    selectRootCandidateIndex 4 [candidate 4 0 90, candidate 4 2 3] = some 1 := by
  decide

theorem equalDistanceUsesLargerSymbolID :
    selectRootCandidateIndex 4 [candidate 4 2 8, candidate 4 2 9] = some 1 := by
  decide

theorem otherSlotsAndUnrecoverableABIsAreSkipped :
    selectRootCandidateIndex 4 [candidate 4 0 1, candidate 5 8 90, candidate 4 9 100 false] = some 0 := by
  decide

theorem missingNominalDistanceIsSkipped :
    selectRootCandidateIndex 4 [⟨4, none, 90, true⟩, candidate 4 0 1] = some 1 := by
  decide

theorem noEligibleDeclarationReturnsNone :
    selectRootCandidateIndex 4 [candidate 5 8 90, candidate 4 9 100 false] = none := by
  decide

end ParserProofs.NativeVTableRootABI.Tests

end

end

section

/-! ## ArtifactTypedWordPlans -/

namespace ParserProofs.Tests.ArtifactTypedWordPlans

open ParserProofs.Runtime

private def text (value : String) : Array UInt64 :=
  #[value.utf8ByteSize.toUInt64] ++ value.toUTF8.data.map UInt8.toUInt64

private def missing : UInt64 := 0xFFFFFFFFFFFFFFFF

#guard
  let input := #[0, 1, 2, 2, 2] ++ text "2.4.20" ++ text "arm64" ++
    #[missing, missing, missing] ++ text "arm64" ++ #[missing]
  let result := LibraryManifestSchemaFFI.run ⟨input⟩
  result.valid && result.words == #[2, 0]

#guard
  let input := #[0, 1, 1, 2, 2] ++ text "2.4.20" ++ text "arm64" ++
    #[missing, missing, missing] ++ text "arm64" ++ #[missing]
  let result := LibraryManifestSchemaFFI.run ⟨input⟩
  result.valid && result.words == #[1, 0, 5]

#guard
  let input := #[1, 1, 2, 2, 2] ++ text "2.4.20" ++ text "arm64" ++
    text "stdlib" ++ text "minimal" ++ text "hash" ++ text "arm64" ++ #[missing]
  let result := LibraryManifestSchemaFFI.run ⟨input⟩
  result.valid && result.words == #[0, 1]

#guard !(LibraryManifestSchemaFFI.run ⟨#[0, 1, 2, 2, 2, 4, 97]⟩).valid

#guard
  let input := #[1, 0, 0] ++ Array.replicate 28 0 ++ #[2, 3]
  let result := LinkPhaseObjectSelectionFFI.run ⟨input⟩
  result.valid && result.source == 2

#guard
  let input := #[0, 0, 0] ++ Array.replicate 28 0 ++ #[0, 3]
  let result := LinkPhaseObjectSelectionFFI.run ⟨input⟩
  result.valid && result.source == 3

#guard !(LinkPhaseObjectSelectionFFI.run ⟨#[0, 0, 0]⟩).valid

end ParserProofs.Tests.ArtifactTypedWordPlans

end

section

namespace ParserProofs.Tests.LinkerArgumentTokenizeWire

open ParserProofs.Runtime.LinkerArgumentTokenize

-- The packed transport starts with length, preserves byte order, and pads only the final word.
#guard packOutput [] == #[0]
#guard packOutput [255] == #[1, 255]
#guard packOutput [0, 1, 2, 3, 4, 5, 6, 255] == #[8, 0xFF06050403020100]
#guard packOutput [0, 1, 2, 3, 4, 5, 6, 255, 128] == #[9, 0xFF06050403020100, 128]
#guard packOutput (List.replicate 17 255) == #[17, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFF, 255]
-- Success and malformed-result bytes use the same framing.
#guard (run ⟨ByteArray.empty⟩).words == #[5, 1]
#guard (run ⟨"a b".toUTF8⟩).words == #[15, 0x0000010000000201, 0x62000000016100]
#guard (run ⟨"'unfinished".toUTF8⟩).words == #[1, 0]
#guard (run ⟨ByteArray.mk #[92]⟩).words == #[1, 0]

#guard (ParserProofs.Runtime.LinkerForceLoadPlan.run ⟨#[0]⟩).output == #[1, 0, 0]
#guard (ParserProofs.Runtime.LinkerForceLoadPlan.run ⟨#[2, 0, 1, 255]⟩).output == #[1, 0, 2, 0, 1, 255]
#guard ([#[], #[18446744073709551615], #[1, 18446744073709551615], #[1, 1, 256], #[0, 0]] : List (Array UInt64)).all fun words => (ParserProofs.Runtime.LinkerForceLoadPlan.run ⟨words⟩).valid == 0
#guard (ParserProofs.Runtime.LinkerArgumentShape.run ⟨#[0, 47, 5, 5, 99, 108, 97, 110, 103, 1, 109, 2, 45, 109, 2, 45, 111, 1, 109]⟩).accepted == 1
#guard ([#[], #[0, 47, 18446744073709551615], #[0, 47, 3, 0, 0], #[0, 47, 3, 0, 0, 1, 256], #[0, 47, 3, 0, 0, 0, 0]] : List (Array UInt64)).all fun words => (ParserProofs.Runtime.LinkerArgumentShape.run ⟨words⟩).valid == 0
end ParserProofs.Tests.LinkerArgumentTokenizeWire

end

section
namespace ParserProofs.Tests.NativeNameManglingWire
open ParserProofs.Runtime.NativeNameMangling
#guard
  let result := run ⟨#[1, 77, 2, 1, 2, 195, 169, 0, 0, 0, 0, 2, 128, 0]⟩
  let expected := ParserProofs.NativeNameMangling.nmMangle {
    moduleName := [77], fqComponents := [⟨[195, 169], 1⟩, ⟨[], 0⟩],
    symbolKind := 0, declKind := 0, signature := [128, 0] }
  result.valid == 1 && result.bytes == (expected.map UInt8.toUInt64).toArray &&
    result.bytes == #[95,75,75,95,77,95,95,49,195,169,95,48,95,95,78,95,95,128,0,95,95,102,101,52,52,52,52,49,48]
#guard
  ([#[], #[18446744073709551615], #[0, 18446744073709551615], #[1, 256],
    #[0, 1, 0], #[0, 0, 0, 0, 1], #[0, 0, 0, 0, 0, 1],
    #[0, 0, 0, 0, 1, 256]] : List (Array UInt64)).all fun words =>
    let result := run ⟨words⟩
    result.valid == 0 && result.bytes.isEmpty
end ParserProofs.Tests.NativeNameManglingWire
end
