import ParserProofs.StdlibArtifactResolution

namespace ParserProofs.Runtime.StdlibArtifactResolutionFFI

open ParserProofs.StdlibArtifactResolution

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index word : UInt64) : IO Unit

def readAll (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut words : Array UInt64 := #[]
  for index in [0:count] do
    words := words.push (readWord context (UInt64.ofNat index))
  return words.toList

def writeWords (context : USize) : List UInt64 → Nat → IO Unit
  | [], _ => pure ()
  | word :: rest, index => do
    writeWord context (UInt64.ofNat index) word
    writeWords context rest (index + 1)

def encodeString (value : String) : List UInt64 :=
  let bytes := value.toUTF8.toList
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

def encodeStrings (values : List String) : List UInt64 :=
  UInt64.ofNat values.length :: values.flatMap encodeString

def decodeExplicitStatus : UInt64 → Option ExplicitArtifactStatus
  | 0 => some .absent
  | 1 => some .pending
  | 2 => some .valid
  | 3 => some .invalid
  | _ => none

def decodePackagedStatus : UInt64 → Option PackagedArtifactStatus
  | 0 => some .missing
  | 1 => some .invalid
  | 2 => some .valid
  | _ => none

def decodeCacheStatus : UInt64 → Option CacheDirectoryStatus
  | 0 => some .pending
  | 1 => some .available
  | 2 => some .unavailable
  | _ => none

def parseResolutionInput (words : List UInt64) :
    Option (ExplicitArtifactStatus × Option Nat × List PackagedArtifactStatus × CacheDirectoryStatus) :=
  match words with
  | explicitWord :: cacheWord :: countWord :: checkedCountWord :: statuses =>
    let candidateCount := if countWord == 18446744073709551615 then none else some countWord.toNat
    if checkedCountWord.toNat != statuses.length then none
    else if candidateCount.isNone && !statuses.isEmpty then none
    else do
      match candidateCount with
      | some count =>
        if count > 6 || statuses.length > count then none else pure ()
      | none => pure ()
      let explicit ← decodeExplicitStatus explicitWord
      let cache ← decodeCacheStatus cacheWord
      let checked ← statuses.mapM decodePackagedStatus
      some (explicit, candidateCount, checked, cache)
  | _ => none

def encodeAction (action : ResolutionAction) : List UInt64 :=
  let (code, index) := actionWords action
  [UInt64.ofNat code, UInt64.ofNat index]

@[export kswiftk_lean_stdlib_artifact_candidate_paths_compute]
def candidatePathsCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount != 1 then return failure
  let profile := readWord context 0
  if profile > 1 then return failure
  let encoded := encodeStrings (artifactCandidatePaths profile.toNat)
  writeWords context encoded 0
  return UInt64.ofNat encoded.length

@[export kswiftk_lean_stdlib_artifact_resolution_compute]
def resolutionCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let input ← readAll context inputCount.toNat
  match parseResolutionInput input with
  | none => return failure
  | some (explicit, candidateCount, checked, cache) =>
    let action := nextAction explicit candidateCount checked cache
    let encoded := encodeAction action
    writeWords context encoded 0
    return UInt64.ofNat encoded.length

end ParserProofs.Runtime.StdlibArtifactResolutionFFI
