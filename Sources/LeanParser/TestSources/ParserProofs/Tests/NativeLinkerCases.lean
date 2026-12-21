import ParserProofs.NativeLinker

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
