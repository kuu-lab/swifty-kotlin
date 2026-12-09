import Init

set_option warningAsError true

namespace ParserProofs.StdlibArtifactCompatibility

def units (value : String) : List Nat := value.toList.map Char.toNat

inductive Profile where
  | full
  | minimal
  deriving DecidableEq, Repr

inductive Rejection where
  | formatVersion
  | moduleName
  | libraryKind
  | kotlinLanguageVersion
  | compilerVersion
  | target
  | profile
  | manifestHash
  deriving DecidableEq, Repr

inductive Decision where
  | compatible (formatVersion : Nat) (profile : Profile)
  | rejected (reason : Rejection) (profile : Profile)
  deriving DecidableEq, Repr

def profileUnits : Profile → List Nat
  | .full => units "full"
  | .minimal => units "minimal"

def profileFromManifest (raw : Option (List Nat)) : Profile :=
  if raw == some (units "minimal") then .minimal else .full

def compatibilityDecision
    (formatVersion : Option Nat)
    (moduleName libraryKind kotlinLanguageVersion compilerVersion target rawProfile stdlibManifestHash : Option (List Nat))
    (expectedKotlinLanguageVersion expectedCompilerVersion expectedTarget requestedProfile expectedManifestHash : List Nat) :
    Decision :=
  let profile := profileFromManifest rawProfile
  if formatVersion != some 1 && formatVersion != some 2 then
    .rejected .formatVersion profile
  else if moduleName != some (units "KSwiftKStdlib") then
    .rejected .moduleName profile
  else if libraryKind != some (units "stdlib") then
    .rejected .libraryKind profile
  else if kotlinLanguageVersion != some expectedKotlinLanguageVersion then
    .rejected .kotlinLanguageVersion profile
  else if compilerVersion != some expectedCompilerVersion then
    .rejected .compilerVersion profile
  else if target != some expectedTarget then
    .rejected .target profile
  else if profileUnits profile != requestedProfile then
    .rejected .profile profile
  else if stdlibManifestHash != some expectedManifestHash then
    .rejected .manifestHash profile
  else
    .compatible (formatVersion.getD 0) profile

private def validInput (profile : Option (List Nat) := none) :
    Option Nat × Option (List Nat) × Option (List Nat) × Option (List Nat) ×
      Option (List Nat) × Option (List Nat) × Option (List Nat) × Option (List Nat) :=
  (some 1, some (units "KSwiftKStdlib"), some (units "stdlib"), some (units "2.4.20"),
    some (units "compiler"), some (units "aarch64-apple-macosx"), profile,
    some (units "hash"))

theorem manifest_v1_is_compatible :
    let (version, moduleName, kind, kotlinVersion, compilerVersion, target, profile, hash) := validInput
    compatibilityDecision version moduleName kind kotlinVersion compilerVersion target profile hash
      (units "2.4.20") (units "compiler") (units "aarch64-apple-macosx") (units "full") (units "hash") =
      .compatible 1 .full := by
  decide

theorem manifest_v2_is_compatible :
    compatibilityDecision (some 2) (some (units "KSwiftKStdlib")) (some (units "stdlib"))
      (some (units "2.4.20")) (some (units "compiler")) (some (units "aarch64-apple-macosx"))
      (some (units "minimal")) (some (units "hash")) (units "2.4.20") (units "compiler")
      (units "aarch64-apple-macosx") (units "minimal") (units "hash") = .compatible 2 .minimal := by
  decide

theorem format_version_precedes_all_other_errors :
    compatibilityDecision (some 3) none none none none none (some (units "minimal")) none
      (units "wrong") (units "wrong") (units "wrong") (units "minimal") (units "wrong") =
      .rejected .formatVersion .minimal := by
  decide

theorem module_name_precedes_library_kind :
    compatibilityDecision (some 1) (some (units "wrong")) (some (units "wrong"))
      (some (units "wrong")) (some (units "wrong")) (some (units "wrong")) none none
      (units "2.4.20") (units "compiler") (units "aarch64-apple-macosx") (units "full")
      (units "hash") = .rejected .moduleName .full := by
  decide

theorem profile_omission_defaults_to_full :
    compatibilityDecision (some 1) (some (units "KSwiftKStdlib")) (some (units "stdlib"))
      (some (units "2.4.20")) (some (units "compiler")) (some (units "aarch64-apple-macosx"))
      none (some (units "hash")) (units "2.4.20") (units "compiler") (units "aarch64-apple-macosx")
      (units "full") (units "hash") = .compatible 1 .full := by
  decide

theorem invalid_profile_defaults_to_full :
    compatibilityDecision (some 1) (some (units "KSwiftKStdlib")) (some (units "stdlib"))
      (some (units "2.4.20")) (some (units "compiler")) (some (units "aarch64-apple-macosx"))
      (some (units "invalid")) (some (units "hash")) (units "2.4.20") (units "compiler")
      (units "aarch64-apple-macosx") (units "full") (units "hash") = .compatible 1 .full := by
  decide

end ParserProofs.StdlibArtifactCompatibility
