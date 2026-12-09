import ParserProofs.StdlibArtifactCompatibility

set_option warningAsError true

namespace ParserProofs.Runtime.StdlibArtifactCompatibilityFFI

open ParserProofs.StdlibArtifactCompatibility

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readUnits (context : USize) (start count : Nat) : Option (List Nat) := do
  let mut units : List Nat := []
  for index in List.range count do
    let unit := readInput context (UInt64.ofNat (start + index))
    if unit > 65535 then
      none
    units := unit.toNat :: units
  return units.reverse

private def readOptionalUnits (context : USize) (inputCount start : Nat) :
    Option (Option (List Nat) × Nat) := do
  if start > inputCount || inputCount - start < 2 then
    none
  let present := readInput context (UInt64.ofNat start)
  if present > 1 then
    none
  let count := (readInput context (UInt64.ofNat (start + 1))).toNat
  if count > inputCount - start - 2 then
    none
  let units ← readUnits context (start + 2) count
  return (if present == 1 then some units else none, start + 2 + count)

private def rejectionCode : Rejection → Nat
  | .formatVersion => 2
  | .moduleName => 3
  | .libraryKind => 4
  | .kotlinLanguageVersion => 5
  | .compilerVersion => 6
  | .target => 7
  | .profile => 8
  | .manifestHash => 9

private def profileCode : Profile → Nat
  | .full => 0
  | .minimal => 1

private def writeDecision (context : USize) (decision : Decision) : IO UInt64 := do
  let (code, version, profile) := match decision with
    | .compatible formatVersion declaredProfile =>
      (formatVersion - 1, formatVersion, declaredProfile)
    | .rejected reason declaredProfile =>
      (rejectionCode reason, 0, declaredProfile)
  writeOutput context 0 (UInt64.ofNat code)
  writeOutput context 1 (UInt64.ofNat version)
  writeOutput context 2 (UInt64.ofNat (profileCode profile))
  return 3

@[export kswiftk_lean_stdlib_artifact_compatibility_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then return failure
  let versionPresent := readInput context 0
  if versionPresent > 1 then return failure
  let rawVersion := (readInput context 1).toNat
  let version := if versionPresent == 1 then some rawVersion else none
  let mut cursor := 2
  let some (moduleName, afterModuleName) := readOptionalUnits context count cursor | return failure
  cursor := afterModuleName
  let some (libraryKind, afterLibraryKind) := readOptionalUnits context count cursor | return failure
  cursor := afterLibraryKind
  let some (kotlinVersion, afterKotlinVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterKotlinVersion
  let some (expectedKotlinVersion, afterExpectedKotlinVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterExpectedKotlinVersion
  let some (compilerVersion, afterCompilerVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterCompilerVersion
  let some (expectedCompilerVersion, afterExpectedCompilerVersion) := readOptionalUnits context count cursor | return failure
  cursor := afterExpectedCompilerVersion
  let some (target, afterTarget) := readOptionalUnits context count cursor | return failure
  cursor := afterTarget
  let some (expectedTarget, afterExpectedTarget) := readOptionalUnits context count cursor | return failure
  cursor := afterExpectedTarget
  let some (rawProfile, afterProfile) := readOptionalUnits context count cursor | return failure
  cursor := afterProfile
  let some (requestedProfile, afterRequestedProfile) := readOptionalUnits context count cursor | return failure
  cursor := afterRequestedProfile
  let some (stdlibManifestHash, afterHash) := readOptionalUnits context count cursor | return failure
  cursor := afterHash
  let some (expectedManifestHash, afterExpectedHash) := readOptionalUnits context count cursor | return failure
  if afterExpectedHash != count then return failure
  let some expectedKotlinVersion := expectedKotlinVersion | return failure
  let some expectedCompilerVersion := expectedCompilerVersion | return failure
  let some expectedTarget := expectedTarget | return failure
  let some requestedProfile := requestedProfile | return failure
  let some expectedManifestHash := expectedManifestHash | return failure
  writeDecision context (compatibilityDecision version moduleName libraryKind kotlinVersion compilerVersion
    target rawProfile stdlibManifestHash expectedKotlinVersion expectedCompilerVersion expectedTarget
    requestedProfile expectedManifestHash)

end ParserProofs.Runtime.StdlibArtifactCompatibilityFFI
