import Init.Omega

set_option warningAsError true

namespace ParserProofs.StdlibArtifactResolution

inductive ExplicitArtifactStatus where
  | absent
  | pending
  | valid
  | invalid
  deriving DecidableEq

inductive PackagedArtifactStatus where
  | missing
  | invalid
  | valid
  deriving DecidableEq

inductive CacheDirectoryStatus where
  | pending
  | available
  | unavailable
  deriving DecidableEq

inductive ResolutionAction where
  | invalidInput
  | inspectExplicit
  | useExplicit
  | rejectExplicit
  | loadPackagedCandidates
  | inspectPackaged (index : Nat)
  | usePackaged (index : Nat)
  | resolveCacheDirectory
  | buildFromCache
  | cacheUnavailable
  deriving DecidableEq

def artifactCandidatePaths (profile : Nat) : List String :=
  let fileName := if profile == 0 then "KSwiftKStdlib.kklib" else "KSwiftKStdlibMinimal.kklib"
  [fileName,
   "stdlib/" ++ fileName,
   "KSwiftK_CompilerCore.resources/" ++ fileName,
   "KSwiftK_CompilerCore.bundle/Contents/Resources/" ++ fileName,
   "CompilerCore_CompilerCore.resources/" ++ fileName,
   "../lib/kswiftk/stdlib/" ++ fileName]

def firstValidIndex : List PackagedArtifactStatus → Nat → Option Nat
  | [], _ => none
  | .valid :: _, index => some index
  | _ :: rest, index => firstValidIndex rest (index + 1)

def nextAction
    (explicit : ExplicitArtifactStatus)
    (candidateCount : Option Nat)
    (checkedCandidates : List PackagedArtifactStatus)
    (cache : CacheDirectoryStatus) : ResolutionAction :=
  match explicit with
  | .pending => .inspectExplicit
  | .valid => .useExplicit
  | .invalid => .rejectExplicit
  | .absent =>
    match candidateCount with
    | none =>
      if checkedCandidates.isEmpty then .loadPackagedCandidates else .invalidInput
    | some count =>
      if checkedCandidates.length > count then .invalidInput
      else
        match firstValidIndex checkedCandidates 0 with
        | some index => .usePackaged index
        | none =>
          if checkedCandidates.length < count then
            .inspectPackaged checkedCandidates.length
          else
            match cache with
            | .pending => .resolveCacheDirectory
            | .available => .buildFromCache
            | .unavailable => .cacheUnavailable

def actionWords : ResolutionAction → Nat × Nat
  | .invalidInput => (0, 0)
  | .inspectExplicit => (1, 0)
  | .useExplicit => (2, 0)
  | .rejectExplicit => (3, 0)
  | .loadPackagedCandidates => (4, 0)
  | .inspectPackaged index => (5, index)
  | .usePackaged index => (6, index)
  | .resolveCacheDirectory => (7, 0)
  | .buildFromCache => (8, 0)
  | .cacheUnavailable => (9, 0)

theorem full_profile_candidate_paths :
    artifactCandidatePaths 0 =
      ["KSwiftKStdlib.kklib",
       "stdlib/KSwiftKStdlib.kklib",
       "KSwiftK_CompilerCore.resources/KSwiftKStdlib.kklib",
       "KSwiftK_CompilerCore.bundle/Contents/Resources/KSwiftKStdlib.kklib",
       "CompilerCore_CompilerCore.resources/KSwiftKStdlib.kklib",
       "../lib/kswiftk/stdlib/KSwiftKStdlib.kklib"] := by
  rfl

theorem minimal_profile_candidate_paths :
    artifactCandidatePaths 1 =
      ["KSwiftKStdlibMinimal.kklib",
       "stdlib/KSwiftKStdlibMinimal.kklib",
       "KSwiftK_CompilerCore.resources/KSwiftKStdlibMinimal.kklib",
       "KSwiftK_CompilerCore.bundle/Contents/Resources/KSwiftKStdlibMinimal.kklib",
       "CompilerCore_CompilerCore.resources/KSwiftKStdlibMinimal.kklib",
       "../lib/kswiftk/stdlib/KSwiftKStdlibMinimal.kklib"] := by
  rfl

theorem explicit_validation_precedes_packaged_candidates :
    nextAction .pending none [] .pending = .inspectExplicit := by
  rfl

theorem valid_explicit_artifact_wins :
    nextAction .valid none [] .pending = .useExplicit := by
  rfl

theorem invalid_explicit_artifact_is_rejected :
    nextAction .invalid none [] .pending = .rejectExplicit := by
  rfl

theorem packaged_candidates_are_checked_in_order :
    nextAction .absent (some 6) [.missing, .invalid] .pending = .inspectPackaged 2 := by
  rfl

theorem first_valid_packaged_candidate_wins :
    nextAction .absent (some 6) [.invalid, .valid, .valid] .pending = .usePackaged 1 := by
  rfl

theorem cache_follows_all_rejected_packaged_candidates :
    nextAction .absent (some 6) [.missing, .invalid, .missing, .invalid, .missing, .invalid] .pending =
      .resolveCacheDirectory := by
  rfl

theorem available_cache_is_built_after_packaged_candidates :
    nextAction .absent (some 0) [] .available = .buildFromCache := by
  rfl

theorem available_cache_is_built_after_all_rejected_packaged_candidates :
    nextAction .absent (some 6) [.missing, .invalid, .missing, .invalid, .missing, .invalid] .available =
      .buildFromCache := by
  rfl

theorem unavailable_cache_is_reported_after_packaged_candidates :
    nextAction .absent (some 0) [] .unavailable = .cacheUnavailable := by
  rfl

theorem unavailable_cache_is_reported_after_all_rejected_packaged_candidates :
    nextAction .absent (some 6) [.missing, .invalid, .missing, .invalid, .missing, .invalid] .unavailable =
      .cacheUnavailable := by
  rfl

end ParserProofs.StdlibArtifactResolution
