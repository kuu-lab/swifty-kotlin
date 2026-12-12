import ParserProofs.Android

set_option warningAsError true

/-!
Typed word binding for Android resource overlay planning.

Transport layout in `words` (one NAT-like value per word):

`[libraryCount, (present, byteCount, bytes...)×, appByteCount, appBytes...]`

Package presence is explicit so a missing package never collides with an
empty package name. Byte values must be in the UInt8 range. The output fixed
fields describe the concatenated variable word list as
`resourceInputOrder ++ extraPackageIndices`.
-/

namespace ParserProofs.Runtime.AndroidResourceOverlay

open ParserProofs.AndroidResourceOverlay

structure Input where
  words : Array UInt64
  hasAppResources : Bool

structure Result where
  valid : Bool
  inputCount : UInt64
  extraPackageCount : UInt64
  appResourceInput : UInt8
  generatesR : Bool
  selections : Array UInt64

def invalidResult : Result :=
  ⟨false, 0, 0, 0, false, #[]⟩

def aoModeCode : AOAppResourceInput → UInt8
  | .none => 0
  | .base => 1
  | .overlay => 2

def takeBytes (words : List Nat) (count : Nat) : Option (AOBytes × List Nat) :=
  if words.length < count then
    none
  else
    let taken := words.take count
    if taken.all fun word => word <= 255 then
      some (taken, words.drop count)
    else
      none

def parseLibraries : Nat → List Nat → Option (List (Option AOBytes) × List Nat)
  | 0, words => some ([], words)
  | count + 1, present :: byteCount :: rest =>
    if present == 0 && byteCount != 0 then
      none
    else if present != 0 && present != 1 then
      none
    else
      match takeBytes rest byteCount with
      | none => none
      | some (bytes, remaining) =>
        match parseLibraries count remaining with
        | none => none
        | some (libraries, tail) =>
          some ((if present == 1 then some bytes else none) :: libraries, tail)
  | _ + 1, _ => none

def decodeWords (words : List Nat) : Option (List (Option AOBytes) × AOBytes) :=
  match words with
  | [] => none
  | count :: rest =>
    match parseLibraries count rest with
    | none => none
    | some (libraries, appCount :: appRest) =>
      match takeBytes appRest appCount with
      | none => none
      | some (appPackage, tail) =>
        if tail.isEmpty then some (libraries, appPackage) else none
    | some (_, []) => none

-- @describe word ParserProofs.Runtime.AndroidResourceOverlay.run
def run (input : Input) : Result :=
  let words := input.words.toList.map UInt64.toNat
  match decodeWords words with
  | none => invalidResult
  | some (libraries, appPackage) =>
    let plan := aoPlan libraries appPackage input.hasAppResources
    let selections := plan.resourceInputOrder ++ plan.extraPackageIndices
    ⟨true,
     UInt64.ofNat plan.resourceInputOrder.length,
     UInt64.ofNat plan.extraPackageIndices.length,
     aoModeCode plan.appResourceInput,
     plan.generatesR,
     selections.map UInt64.ofNat |>.toArray⟩

end ParserProofs.Runtime.AndroidResourceOverlay

namespace ParserProofs.Runtime.AndroidSDKPlatformFFI

open ParserProofs.AndroidSDKVersion
open ParserProofs.AndroidSDKPlatform

@[extern "kswiftk_lean_word_plan_read_input"]
opaque avReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque avWriteOutput (context : USize) (index value : UInt64) : IO Unit

def avReadBytes (context : USize) (start count : Nat) : IO (Option AVBytes) := do
  let mut bytes : Array UInt8 := #[]
  let mut valid := true
  for offset in [0:count] do
    let word := avReadInput context (start + offset).toUInt64
    if word.toNat <= 255 then
      bytes := bytes.push word.toUInt8
    else
      valid := false
  if valid then
    return some bytes.toList
  return none

/-!
Input words: `[requestPresent, candidateCount, (byteCount, candidateBytes...)..., requestBytes...]`.
Output words: `[0]` for empty, `[1, index]` for selected, or
`[2, installedIndices...]` for a missing request. Indices use input order.
-/

@[export kswiftk_lean_android_sdk_platform_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  if count < 2 then
    return failure
  let requestPresent := avReadInput context 0
  let candidateCount := (avReadInput context 1).toNat
  if requestPresent > 1 || candidateCount > count - 2 then
    return failure
  let mut cursor := 2
  let mut versions : Array AVBytes := #[]
  for _ in [0:candidateCount] do
    if cursor >= count then
      return failure
    let length := (avReadInput context cursor.toUInt64).toNat
    cursor := cursor + 1
    if length > count - cursor then
      return failure
    let some version ← avReadBytes context cursor length | return failure
    versions := versions.push version
    cursor := cursor + length
  let mut requested := none
  if requestPresent == 1 then
    let some version ← avReadBytes context cursor (count - cursor) | return failure
    requested := some version
  else if cursor != count then
    return failure
  match select versions.toList requested with
  | .empty =>
    avWriteOutput context 0 0
    return 1
  | .selected index =>
    avWriteOutput context 0 1
    avWriteOutput context 1 index.toUInt64
    return 2
  | .requestedMissing installed =>
    avWriteOutput context 0 2
    for (index, offset) in installed.zipIdx do
      avWriteOutput context (offset + 1).toUInt64 index.toUInt64
    return (installed.length + 1).toUInt64

end ParserProofs.Runtime.AndroidSDKPlatformFFI

/-
Record-shaped Android SDK version decisions for the generated scan binding.
Operations 0 and 1 use `[operation, leftByteCount, rightByteCount, left bytes..., right bytes...]`.
Operation 2 uses `[2, hasRequest, candidateCount, candidates...]`, where each candidate is
`[matchesRequest, byteCount, bytes...]`; its variable output is the build-tools plan encoding.
Operation 3 uses `[3, executableIndexOrMaxWord, fallbackIndex]` and returns the selected index.
-/

namespace ParserProofs.Runtime.AndroidSDKVersion

open ParserProofs.AndroidSDKVersion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  result : UInt64
  output : Array UInt64

private def invalidResult : Result := ⟨0, 0, #[]⟩

private def readBytes (vals : Array UInt64) (start count : Nat) : Option AVBytes :=
  if start > vals.size || count > vals.size - start then none
  else
    let words := (List.range count).map fun offset => vals.getD (start + offset) 0
    if words.any fun word => word.toNat > 255 then none
    else some (words.map fun word => word.toUInt8)

private def byteWordsAreValid (words : List UInt64) : Bool :=
  words.all fun word => word.toNat <= 255

private def parseBuildToolsCandidates (hasRequest : UInt64) : Nat → List UInt64 → Option (List BuildToolsCandidate)
  | 0, words =>
    if words.isEmpty then some [] else none
  | count + 1, matchesWord :: byteCountWord :: rest =>
    let byteCount := byteCountWord.toNat
    if matchesWord > hasRequest || rest.length < byteCount then
      none
    else
      let byteWords := rest.take byteCount
      if !byteWordsAreValid byteWords then
        none
      else
        let bytes := byteWords.map fun word => word.toUInt8
        match parseBuildToolsCandidates hasRequest count (rest.drop byteCount) with
        | some tail => some (⟨bytes, matchesWord == 1⟩ :: tail)
        | none => none
  | _ + 1, _ => none

private def encodeNatList (values : List Nat) : List UInt64 :=
  values.map fun value => UInt64.ofNat value

private def encodeBuildToolsPlan : BuildToolsPlan → List UInt64
  | .useRequested => [0]
  | .missingRequested installed => 1 :: encodeNatList installed
  | .probe order fallback => 2 :: UInt64.ofNat fallback :: encodeNatList order
  | .empty => [3]

-- @describe word ParserProofs.Runtime.AndroidSDKVersion.run
def run (input : Input) : Result :=
  let vals := input.words
  if vals.size < 3 then invalidResult
  else
    let operation := (vals.getD 0 0).toNat
    if operation == 2 then
      let hasRequest := vals.getD 1 0
      let count := (vals.getD 2 0).toNat
      if hasRequest > 1 then invalidResult
      else
        match parseBuildToolsCandidates hasRequest count (vals.toList.drop 3) with
        | none => invalidResult
        | some candidates =>
          let output := encodeBuildToolsPlan (avBuildToolsPlan (hasRequest == 1) candidates)
          ⟨1, output.head?.getD 0, output.toArray⟩
    else if operation == 3 then
      if vals.size != 3 then invalidResult
      else
        let observed := vals.getD 1 0
        let executable := if observed == (18446744073709551615 : UInt64) then none else some observed.toNat
        let selected := avBuildToolsSelection executable (vals.getD 2 0).toNat
        ⟨1, UInt64.ofNat selected, #[UInt64.ofNat selected]⟩
    else if operation > 1 then invalidResult
    else
      let leftCount := (vals.getD 1 0).toNat
      let rightCount := (vals.getD 2 0).toNat
      if vals.size != 3 + leftCount + rightCount then invalidResult
      else
        match readBytes vals 3 leftCount, readBytes vals (3 + leftCount) rightCount with
        | some left, some right =>
          let decision :=
            if operation == 0 then
              avPlatformVersionMatches left right
            else
              avVersionAscending left right
          ⟨1, if decision then 1 else 0, #[]⟩
        | _, _ => invalidResult

end ParserProofs.Runtime.AndroidSDKVersion

namespace ParserProofs.Runtime.AndroidXMLAttributeOrderFFI

open ParserProofs.AndroidXMLAttributeOrder

@[extern "kswiftk_lean_word_plan_read_input"]
private opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
private opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/-- Input contains length-prefixed name prefixes in Swift's stable name order.
    Each character is its ASCII value or zero. Output indexes that input name order. -/
@[export kswiftk_lean_android_xml_attribute_order_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let count := inputCount.toNat
  let mut cursor := 0
  let mut names := []
  while cursor < count do
    let length := (readInput context cursor.toUInt64).toNat
    cursor := cursor + 1
    if length > count - cursor then return failure
    let mut name := []
    for _ in [:length] do
      let word := readInput context cursor.toUInt64
      if word > 127 then return failure
      name := word.toUInt8 :: name
      cursor := cursor + 1
    names := name.reverse :: names
  let indices := orderedIndices names.reverse
  for (index, position) in indices.zipIdx do
    writeOutput context position.toUInt64 index.toUInt64
  return indices.length.toUInt64

end ParserProofs.Runtime.AndroidXMLAttributeOrderFFI

namespace ParserProofs.Runtime.AndroidXMLEscapeFFI

@[export kswiftk_lean_android_xml_escape_compute]
def compute (input : ByteArray) : ByteArray :=
  ParserProofs.AndroidXMLEscape.escape input

end ParserProofs.Runtime.AndroidXMLEscapeFFI

/-
Byte-array Android XML serialization for the generated word binding.
Input is a flat preorder event stream with explicit depths and child counts.
-/


namespace ParserProofs.Runtime.AndroidXMLSerialization

open ParserProofs.AndroidXMLSerialization

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  if bytes.length < 8 then
    none
  else
    let value := (bytes.take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) :=
  match readU64LE bytes with
  | none => none
  | some (length, rest) =>
    if rest.length < length then none else some (rest.take length, rest.drop length)

def readAttributes : Nat → List UInt8 → List XMLAttribute → Option (List XMLAttribute × List UInt8)
  | 0, bytes, acc => some (acc.reverse, bytes)
  | count + 1, bytes, acc =>
    match readBytes bytes with
    | none => none
    | some (key, afterKey) =>
      match readBytes afterKey with
      | none => none
      | some (value, afterValue) => readAttributes count afterValue ((key, value) :: acc)

def readEvent (bytes : List UInt8) : Option (XMLEvent × List UInt8) :=
  match readU64LE bytes with
  | none => none
  | some (kind, afterKind) =>
    match readU64LE afterKind with
    | none => none
    | some (depth, afterDepth) =>
      match readBytes afterDepth with
      | none => none
      | some (name, afterName) =>
        if kind == 1 then
          match readU64LE afterName with
          | none => none
          | some (attributeCount, afterAttributeCount) =>
            match readAttributes attributeCount afterAttributeCount [] with
            | none => none
            | some (attributes, afterAttributes) =>
              match readBytes afterAttributes with
              | none => none
              | some (text, afterText) =>
                match readU64LE afterText with
                | none => none
                | some (childCount, rest) =>
                  some (.start depth name attributes text childCount, rest)
        else if kind == 0 then
          some (.end depth name, afterName)
        else
          none

def readEvents : Nat → List UInt8 → List XMLEvent → Option (List XMLEvent × List UInt8)
  | 0, bytes, acc => some (acc.reverse, bytes)
  | count + 1, bytes, acc =>
    match readEvent bytes with
    | none => none
    | some (event, rest) => readEvents count rest (event :: acc)

def parseEvents (bytes : List UInt8) : Option (List XMLEvent) :=
  match readU64LE bytes with
  | none => none
  | some (count, rest) =>
    match readEvents count rest [] with
    | some (events, []) => some events
    | _ => none

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packBytesLoop (bytes : List UInt8) (offset : Nat) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if offset < bytes.length then
      let chunk := (bytes.drop offset).take 8
      packBytesLoop bytes (offset + 8) (acc.push (packChunk chunk)) fuel
    else
      acc

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let packed := packBytesLoop bytes 0 #[] (bytes.length / 8 + 1)
  #[UInt64.ofNat bytes.length] ++ packed

-- @describe word ParserProofs.Runtime.AndroidXMLSerialization.run
def run (input : ScanInput) : ScanResult :=
  match parseEvents input.bytes.toList with
  | some events => ⟨packOutput (serializeEvents events)⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.AndroidXMLSerialization
