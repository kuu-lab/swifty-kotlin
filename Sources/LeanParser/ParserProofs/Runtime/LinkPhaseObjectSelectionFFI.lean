import ParserProofs.LinkPhaseObjectSelection

set_option warningAsError true

namespace ParserProofs.Runtime.LinkPhaseObjectSelectionFFI

open ParserProofs.LinkPhaseObjectSelection

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readOptionalNat (context : USize) (inputCount start : Nat) :
    IO (Option (Option Nat × Nat)) := do
  if start > inputCount || inputCount - start < 2 then
    return none
  let present := readInput context (UInt64.ofNat start)
  let value := readInput context (UInt64.ofNat (start + 1))
  if present > 1 then return none
  return some (if present == 1 then some value.toNat else none, start + 2)

private def readBool (context : USize) (inputCount index : Nat) : IO (Option Bool) := do
  if index >= inputCount then return none
  let value := readInput context (UInt64.ofNat index)
  if value > 1 then return none
  return some (value == 1)

private def readUnits (context : USize) (inputCount start count : Nat) :
    IO (Option (List Nat)) := do
  if start > inputCount || count > inputCount - start then return none
  let mut units : List Nat := []
  for index in List.range count do
    let value := readInput context (UInt64.ofNat (start + index))
    if value > 65535 then return none
    units := value.toNat :: units
  return some units.reverse

private def readOptionalUnits (context : USize) (inputCount start : Nat) :
    IO (Option (Option (List Nat) × Nat)) := do
  if start > inputCount || inputCount - start < 2 then return none
  let present := readInput context (UInt64.ofNat start)
  let count := (readInput context (UInt64.ofNat (start + 1))).toNat
  if present > 1 || count > inputCount - start - 2 then return none
  let units ← readUnits context inputCount (start + 2) count
  match units with
  | none => return none
  | some value => return some ((if present == 1 then some value else none), start + 2 + count)

private def parseInput (context : USize) (inputCount : Nat) : IO (Option Input) := do
  let some hasManifestObjects ← readBool context inputCount 0 | return none
  let some includesRuntime ← readBool context inputCount 1 | return none
  let some prelinkedObjectIsUsable ← readBool context inputCount 2 | return none
  let some (manifestFormatVersion, afterManifestVersion) ← readOptionalNat context inputCount 3 | return none
  let some (prelinkedFormatVersion, afterPrelinkedVersion) ←
    readOptionalNat context inputCount afterManifestVersion | return none
  let some (libraryKind, afterLibraryKind) ← readOptionalUnits context inputCount afterPrelinkedVersion | return none
  let some (stdlibManifestHash, afterStdlibHash) ← readOptionalUnits context inputCount afterLibraryKind | return none
  let some (expectedStdlibManifestHash, afterExpectedStdlibHash) ← readOptionalUnits context inputCount afterStdlibHash | return none
  let some (compilerVersion, afterCompilerVersion) ← readOptionalUnits context inputCount afterExpectedStdlibHash | return none
  let some (expectedCompilerVersion, afterExpectedCompilerVersion) ← readOptionalUnits context inputCount afterCompilerVersion | return none
  let some (prelinkedCompilerVersion, afterPrelinkedCompilerVersion) ← readOptionalUnits context inputCount afterExpectedCompilerVersion | return none
  let some (prelinkedRuntimeFingerprint, afterRuntimeFingerprint) ← readOptionalUnits context inputCount afterPrelinkedCompilerVersion | return none
  let some (expectedRuntimeFingerprint, afterExpectedRuntimeFingerprint) ← readOptionalUnits context inputCount afterRuntimeFingerprint | return none
  let some (prelinkedLinkPlanKey, afterLinkPlanKey) ← readOptionalUnits context inputCount afterExpectedRuntimeFingerprint | return none
  let some (expectedLinkPlanKey, afterExpectedLinkPlanKey) ← readOptionalUnits context inputCount afterLinkPlanKey | return none
  let some (manifestTarget, afterManifestTarget) ← readOptionalUnits context inputCount afterExpectedLinkPlanKey | return none
  let some (expectedTarget, afterExpectedTarget) ← readOptionalUnits context inputCount afterManifestTarget | return none
  if inputCount - afterExpectedTarget != 2 then return none
  let manifestObjectCount := (readInput context (UInt64.ofNat afterExpectedTarget)).toNat
  let directoryObjectCount := (readInput context (UInt64.ofNat (afterExpectedTarget + 1))).toNat
  return some {
    manifestObjectsPresent := hasManifestObjects
    manifestFormatVersion := manifestFormatVersion
    libraryKind := libraryKind
    stdlibManifestHash := stdlibManifestHash
    expectedStdlibManifestHash := expectedStdlibManifestHash
    compilerVersion := compilerVersion
    expectedCompilerVersion := expectedCompilerVersion
    prelinkedCompilerVersion := prelinkedCompilerVersion
    prelinkedFormatVersion := prelinkedFormatVersion
    prelinkedObjectIncludesRuntime := includesRuntime
    prelinkedObjectIsUsable := prelinkedObjectIsUsable
    prelinkedRuntimeFingerprint := prelinkedRuntimeFingerprint
    expectedRuntimeFingerprint := expectedRuntimeFingerprint
    prelinkedLinkPlanKey := prelinkedLinkPlanKey
    expectedLinkPlanKey := expectedLinkPlanKey
    manifestTarget := manifestTarget
    expectedTarget := expectedTarget
    manifestObjectCount := manifestObjectCount
    directoryObjectCount := directoryObjectCount
  }

private def sourceCode : Source → Nat
  | .none => 0
  | .prelinkedRuntime => 1
  | .manifestObjects => 2
  | .directoryObjects => 3

@[export kswiftk_lean_link_phase_object_selection_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let parsed ← parseInput context inputCount.toNat
  match parsed with
  | none => return failure
  | some input =>
    writeOutput context 0 (UInt64.ofNat (sourceCode (selectSource input)))
    return 1

end ParserProofs.Runtime.LinkPhaseObjectSelectionFFI
