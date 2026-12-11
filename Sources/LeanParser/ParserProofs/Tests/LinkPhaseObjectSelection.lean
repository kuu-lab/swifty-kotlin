import ParserProofs.LinkPhaseObjectSelection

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
