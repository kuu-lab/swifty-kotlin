import ParserProofs.Android
import ParserProofs.Runtime.DescriptionTransport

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
    else do
      let (bytes, remaining) ← takeBytes rest byteCount
      let (libraries, tail) ← parseLibraries count remaining
      some ((if present == 1 then some bytes else none) :: libraries, tail)
  | _ + 1, _ => none

def decodeWords (words : List Nat) : Option (List (Option AOBytes) × AOBytes) :=
  match words with
  | [] => none
  | count :: rest =>
    match parseLibraries count rest with
    | none => none
    | some (libraries, appCount :: appRest) => do
      let (appPackage, tail) ← takeBytes appRest appCount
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

private def readBytes (wordAt : Nat → Option UInt64) (start count : Nat) : Option AVBytes := do
  let mut bytes : Array UInt8 := #[]
  for offset in [0:count] do
    let some word := wordAt (start + offset) | return ← none
    if word > 255 then return ← none
    bytes := bytes.push word.toUInt8
  return bytes.toList

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  tag : UInt8
  indices : Array UInt64

/-!
Input words: `[requestPresent, candidateCount, (byteCount, candidateBytes...)..., requestBytes...]`.
Tags: 0 for empty, 1 for selected, and 2 for missing request.
Indices use input order. Invalid input is distinct from an empty selection.
-/
private def plan (count : Nat) (wordAt : Nat → Option UInt64) : Option Result := do
  let requestPresent ← wordAt 0
  let candidateCount := (← wordAt 1).toNat
  if requestPresent > 1 || candidateCount > count - 2 then return ← none
  let mut cursor := 2
  let mut versions : Array AVBytes := #[]
  for _ in [0:candidateCount] do
    let length := (← wordAt cursor).toNat
    cursor := cursor + 1
    if length > count - cursor then return ← none
    let version ← readBytes wordAt cursor length
    versions := versions.push version
    cursor := cursor + length
  let mut requested := none
  if requestPresent == 1 then
    requested := some (← readBytes wordAt cursor (count - cursor))
  else if cursor != count then
    return ← none
  match select versions.toList requested with
  | .empty => return ⟨true, 0, #[]⟩
  | .selected index => return ⟨true, 1, #[index.toUInt64]⟩
  | .requestedMissing installed => return ⟨true, 2, (installed.map Nat.toUInt64).toArray⟩

-- @describe word ParserProofs.Runtime.AndroidSDKPlatformFFI.run
def run (input : Input) : Result :=
  (plan input.words.size fun index => input.words[index]?).getD ⟨false, 0, #[]⟩

/-- The historical entry keeps its tag in the output buffer and its failure sentinel. -/
@[export kswiftk_lean_android_sdk_platform_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let count := inputCount.toNat
  let some result := plan count (fun index =>
    if index < count then some (avReadInput context index.toUInt64) else none)
    | return 18446744073709551615
  avWriteOutput context 0 (UInt64.ofNat result.tag.toNat)
  for index in [:result.indices.size] do
    avWriteOutput context (index + 1).toUInt64 (result.indices.getD index 0)
  return (result.indices.size + 1).toUInt64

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
        do
          let tail ← parseBuildToolsCandidates hasRequest count (rest.drop byteCount)
          some (⟨bytes, matchesWord == 1⟩ :: tail)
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

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  indices : Array UInt64

/-- Input contains length-prefixed name prefixes in Swift's stable name order.
    Each character is its ASCII value or zero. Output indexes that input name order. -/
private def decodeNames (count : Nat) (wordAt : Nat → Option UInt64) : Option (List (List UInt8)) := do
  let mut cursor := 0
  let mut names := []
  while cursor < count do
    let length := (← wordAt cursor).toNat
    cursor := cursor + 1
    if length > count - cursor then return ← none
    let mut name := []
    for _ in [:length] do
      let word ← wordAt cursor
      if word > 127 then return ← none
      name := word.toUInt8 :: name
      cursor := cursor + 1
    names := name.reverse :: names
  return names.reverse

private def plan (count : Nat) (wordAt : Nat → Option UInt64) : Option (Array UInt64) :=
  (decodeNames count wordAt).map fun names => ((orderedIndices names).map Nat.toUInt64).toArray

-- @describe word ParserProofs.Runtime.AndroidXMLAttributeOrderFFI.run
def run (input : Input) : Result :=
  match plan input.words.size (fun index => input.words[index]?) with
  | none => ⟨false, #[]⟩
  | some indices => ⟨true, indices⟩

/-- The historical entry writes just the indices, with UInt64.max on malformed input. -/
@[export kswiftk_lean_android_xml_attribute_order_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let count := inputCount.toNat
  let some indices := plan count (fun index =>
    if index < count then some (readInput context index.toUInt64) else none)
    | return 18446744073709551615
  for position in [:indices.size] do
    writeOutput context position.toUInt64 (indices.getD position 0)
  return indices.size.toUInt64

end ParserProofs.Runtime.AndroidXMLAttributeOrderFFI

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

def readBytes (bytes : List UInt8) : Option (List UInt8 × List UInt8) := do
  let (length, rest) ← readU64LE bytes
  if rest.length < length then none else some (rest.take length, rest.drop length)

@[specialize] private def readAttributeWith
    (readValue : σ → Option (List UInt8 × σ)) (state : σ) : Option (XMLAttribute × σ) := do
  let (key, afterKey) ← readValue state
  let (value, afterValue) ← readValue afterKey
  some ((key, value), afterValue)

@[specialize] private def readEventWith
    (readWord : σ → Option (Nat × σ)) (readValue : σ → Option (List UInt8 × σ))
    (state : σ) : Option (XMLEvent × σ) := do
  let (kind, afterKind) ← readWord state
  let (depth, afterDepth) ← readWord afterKind
  let (name, afterName) ← readValue afterDepth
  if kind == 1 then do
    let (attributeCount, afterAttributeCount) ← readWord afterName
    let (attributes, afterAttributes) ← DescriptionTransport.readMany
      (readAttributeWith readValue) attributeCount afterAttributeCount
    let (text, afterText) ← readValue afterAttributes
    let (childCount, rest) ← readWord afterText
    some (.start depth name attributes text childCount, rest)
  else if kind == 0 then
    some (.end depth name, afterName)
  else
    none

def readAttributes (count : Nat) (bytes : List UInt8) (acc : List XMLAttribute) :
    Option (List XMLAttribute × List UInt8) := do
  let (attributes, rest) ← DescriptionTransport.readMany (readAttributeWith readBytes) count bytes
  some (acc.foldl (fun out value => value :: out) attributes, rest)

def readEvent (bytes : List UInt8) : Option (XMLEvent × List UInt8) :=
  readEventWith readU64LE readBytes bytes

def readEvents (count : Nat) (bytes : List UInt8) (acc : List XMLEvent) :
    Option (List XMLEvent × List UInt8) := do
  let (events, rest) ← DescriptionTransport.readMany readEvent count bytes
  some (acc.foldl (fun out value => value :: out) events, rest)

def parseEvents (bytes : List UInt8) : Option (List XMLEvent) := do
  let (count, rest) ← readU64LE bytes
  match readEvents count rest [] with
  | some (events, []) => some events
  | _ => none

private def readBytesAt (bytes : ByteArray) (pos : Nat) : Option (List UInt8 × Nat) := do
  let (length, start) ← DescriptionTransport.readU64 bytes pos
  let finish := start + length
  guard (finish ≤ bytes.size)
  some ((bytes.extract start finish).toList, finish)

private def parseEventsAt (bytes : ByteArray) : Option (List XMLEvent) := do
  let (count, start) ← DescriptionTransport.readU64 bytes 0
  let (events, finish) ← DescriptionTransport.readMany
    (readEventWith (DescriptionTransport.readU64 bytes) (readBytesAt bytes)) count start
  guard (finish == bytes.size)
  some events

-- @describe word ParserProofs.Runtime.AndroidXMLSerialization.run
def run (input : ScanInput) : ScanResult :=
  match parseEventsAt input.bytes with
  | some events => ⟨DescriptionTransport.packByteArray (serializeEvents events).toByteArray⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.AndroidXMLSerialization
