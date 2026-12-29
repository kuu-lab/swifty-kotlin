import ParserProofs.Maven
import ParserProofs.Runtime.WordReader

set_option warningAsError true

namespace ParserProofs.Runtime.MavenCoordinate

structure Input where
  characters : ByteArray

structure Result where
  valid : Bool
  firstColon : UInt64
  secondColon : UInt64
  deriving DecidableEq

-- @describe word ParserProofs.Runtime.MavenCoordinate.run
def run (input : Input) : Result := Id.run do
  let invalid : Result := ⟨false, 0, 0⟩
  let mut firstColon := 0
  let mut secondColon := 0
  for i in [:input.characters.size] do
    match input.characters[i]! with
    | 0 => pure ()
    | 58 =>
      if firstColon == 0 then
        if i == 0 then return invalid
        firstColon := i
      else
        if secondColon != 0 || i == firstColon + 1 then return invalid
        secondColon := i
    | _ => return invalid
  if secondColon == 0 || secondColon + 1 == input.characters.size then
    return invalid
  return ⟨true, firstColon.toUInt64, secondColon.toUInt64⟩

end ParserProofs.Runtime.MavenCoordinate

namespace ParserProofs.Runtime.MavenDependencyTraversalFFI

open ParserProofs.MavenDependencyTraversal

@[extern "kswiftk_lean_maven_traversal_read_excluded"]
opaque readExcluded (context index : USize) : UInt64

@[extern "kswiftk_lean_maven_traversal_read_edge"]
opaque readEdge (context index : USize) : IO (UInt64 × UInt64 × Bool)

@[extern "kswiftk_lean_maven_traversal_emit_request"]
opaque emitRequest (context : USize) (version : UInt64) (strict : Bool) : IO Unit

@[extern "kswiftk_lean_maven_traversal_load_descriptor"]
opaque loadDescriptor (context : USize) (moduleID : UInt64) : IO (USize × USize)

@[extern "kswiftk_lean_maven_traversal_finish_module"]
opaque finishModule (context : USize) (moduleID : UInt64) : IO Unit

private def readEdges (context : USize) (start count : Nat) : IO (Array Edge) := do
  let mut edges := Array.emptyWithCapacity count
  for index in [start:start + count] do
    let (moduleID, version, strict) ← readEdge context (USize.ofNat index)
    edges := edges.push ⟨moduleID, ⟨version, strict⟩⟩
  return edges

private def load (context : USize) (moduleID : UInt64)
    (requests : List Request) : IO (Option Descriptor) := do
  for entry in requests do
    emitRequest context entry.version entry.strict
  let (count, constraintCount) ← loadDescriptor context moduleID
  if count == USize.ofNat (USize.size - 1) then return none
  let constraints ← readEdges context 0 constraintCount.toNat
  let dependencies ← readEdges context constraintCount.toNat (count.toNat - constraintCount.toNat)
  return some ⟨constraints, dependencies⟩

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.MavenDependencyTraversalFFI.compute ParserProofs.Runtime.MavenDependencyTraversalFFI.readExcluded ParserProofs.Runtime.MavenDependencyTraversalFFI.readEdge ParserProofs.Runtime.MavenDependencyTraversalFFI.loadDescriptor ParserProofs.Runtime.MavenDependencyTraversalFFI.emitRequest ParserProofs.Runtime.MavenDependencyTraversalFFI.finishModule
@[export kswiftk_lean_maven_traversal_compute]
def compute (context rootCount excludedCount : USize) : IO Unit := do
  let mut excluded : Std.HashSet UInt64 := {}
  for index in [:excludedCount.toNat] do
    excluded := excluded.insert (readExcluded context (USize.ofNat index))
  let roots ← readEdges context 0 rootCount.toNat
  let result ← traverse excluded roots (load context)
  for moduleID in result.order do
    for entry in requestsFor result moduleID do
      emitRequest context entry.version entry.strict
    finishModule context moduleID

end ParserProofs.Runtime.MavenDependencyTraversalFFI

namespace ParserProofs.Runtime

private def readMavenBytes (count : Nat) : WordReader.Reader (List UInt8) :=
  WordReader.times count do
    let value ← WordReader.word
    guard (value ≤ 255)
    return value.toUInt8

private def readMavenString : WordReader.Reader (List UInt8) := do
  let count ← WordReader.nat
  readMavenBytes count

end ParserProofs.Runtime

/-
Record-shaped Maven managed-version merge for the generated scan binding.
Input is `[inheritedCount, entries..., explicitCount, entries..., bomCount,
(entryCount, entries...)...]` where each entry is three length-prefixed UTF-8
byte strings (group, artifact, version). The trailing array reproduces the
original `[count, merged entries...]` encoding. Malformed input reports
valid = 0.
-/

namespace ParserProofs.Runtime.MavenManagedVersions

open ParserProofs.MavenManagedVersions

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def encodeBytes (bytes : MVBytes) : List UInt64 :=
  [UInt64.ofNat bytes.length] ++ bytes.map fun byte => UInt64.ofNat byte.toNat

private def encodeEntry (entry : MVEntry) : List UInt64 :=
  encodeBytes entry.1.1 ++ encodeBytes entry.1.2 ++ encodeBytes entry.2

private def readEntries : WordReader.Reader MVEntries :=
  WordReader.counted do
    let group ← readMavenString
    let artifact ← readMavenString
    let version ← readMavenString
    return ((group, artifact), version)

private def readInput : WordReader.Reader (MVEntries × MVEntries × MVBoms) := do
  return (← readEntries, ← readEntries, ← WordReader.counted readEntries)

-- @describe word ParserProofs.Runtime.MavenManagedVersions.run
def run (input : Input) : Result :=
  match WordReader.decodeAll readInput input.words with
  | none => ⟨0, #[]⟩
  | some (inherited, explicit, boms) =>
    let merged := mvMerge inherited explicit boms
    ⟨1, (([UInt64.ofNat merged.length] ++ merged.flatMap encodeEntry) : List UInt64).toArray⟩

end ParserProofs.Runtime.MavenManagedVersions

/-
Record-shaped Maven POM property expansion for the generated scan binding.
Input is `[textCount, propertyCount, text bytes..., (keyCount, valueCount,
key bytes..., value bytes...)...]`; the trailing array reproduces the original
length-prefixed expanded-byte encoding. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.MavenPOMExpansion

open ParserProofs.MavenPOMExpansion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def mpEncodeOutput (bytes : MPBytes) : List UInt64 :=
  UInt64.ofNat bytes.length :: bytes.map fun byte => UInt64.ofNat byte.toNat

private def readInput : WordReader.Reader (MPBytes × List MPProperty) := do
  let textCount ← WordReader.nat
  let propertyCount ← WordReader.nat
  let text ← readMavenBytes textCount
  let properties ← WordReader.times propertyCount do
    let keyCount ← WordReader.nat
    let valueCount ← WordReader.nat
    let key ← readMavenBytes keyCount
    let value ← readMavenBytes valueCount
    return (key, value)
  return (text, properties)

-- @describe word ParserProofs.Runtime.MavenPOMExpansion.run
def run (input : Input) : Result :=
  match WordReader.decodeAll readInput input.words with
  | none => ⟨0, #[]⟩
  | some (text, properties) =>
    ⟨1, (mpEncodeOutput (mpExpand text properties)).toArray⟩

end ParserProofs.Runtime.MavenPOMExpansion

namespace ParserProofs.Runtime.MavenRepositoryCache

open ParserProofs.MavenRepositoryFetch

structure Input where
  hasArtifact : Bool
  hasMarker : Bool
  offline : Bool

structure Result where
  code : UInt8

-- @describe scalar ParserProofs.Runtime.MavenRepositoryCache.run
def run (input : Input) : Result :=
  ⟨match decideCache input.hasArtifact input.hasMarker input.offline with
   | .returnCached => 0
   | .returnMissing => 1
   | .rejectOffline => 2
   | .searchRepositories => 3⟩

end ParserProofs.Runtime.MavenRepositoryCache

namespace ParserProofs.Runtime.MavenRepositorySearch

open ParserProofs.MavenRepositoryFetch

structure Input where
  bytes : ByteArray
  found : Bool
  hasNext : Bool

structure Result where
  code : UInt8

-- An invalid UTF-8 byte sequence cannot equal the literal ".module".
-- Use an empty representative in that case, preserving all decision outcomes
-- without constructing an invalid Lean String from external bytes.
-- @describe word ParserProofs.Runtime.MavenRepositorySearch.run
def run (input : Input) : Result :=
  let suffix := (String.fromUTF8? input.bytes).getD ""
  ⟨match decideSearch input.found input.hasNext suffix with
   | .tryRepository => 0
   | .storeArtifact => 1
   | .markMissing => 2
   | .returnMissing => 3⟩

end ParserProofs.Runtime.MavenRepositorySearch

namespace ParserProofs.Runtime

open ParserProofs.MavenVersion

private def readEncodedParts (vals : Array UInt64) (stop cursor : Nat) : Option (List Part × Nat) :=
  let rec go (index : Nat) (parts : List Part) : Option (List Part × Nat) :=
    if index >= stop then some (parts.reverse, index)
    else
      let length := (vals.getD index 0).toNat
      if length == 0 then
        if index + 1 >= stop then none
        else go (index + 2) (.number (vals.getD (index + 1) 0).toNat :: parts)
      else
        if length > stop - (index + 1) then none
        else
          let byteWords := (List.range length).map fun offset => vals.getD (index + 1 + offset) 0
          if byteWords.any fun byte => byte > 255 then none
          else
            let key := byteWords.map fun byte => byte.toUInt8
            go (index + 1 + length) (.word key :: parts)
  termination_by stop - index
  if cursor > stop then none
  else go cursor []

end ParserProofs.Runtime

/-
Record-shaped Maven request selection for the generated scan binding. Input is
`[requestCount, (strict, encodedLength, encoded parts...)...]`; the selected
position is the fixed output. Malformed input and the no-selection case report
valid = 0.
-/

namespace ParserProofs.Runtime.MavenRequests

open ParserProofs.MavenVersion
open ParserProofs.MavenRequests

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  position : UInt64

private def readRequests (vals : Array UInt64) (cursor count inputCount : Nat) :
    Option (Array MRRequest × Nat) :=
  let rec go (next : Nat) (remaining : Nat) (requests : Array MRRequest) : Option (Array MRRequest × Nat) :=
    match remaining with
    | 0 => some (requests, next)
    | n + 1 =>
      if next + 2 > inputCount then none
      else
        let strictWord := vals.getD next 0
        if strictWord > 1 then none
        else
          let encodedLength := (vals.getD (next + 1) 0).toNat
          let start := next + 2
          if encodedLength > inputCount - start then none
          else
            let stop := start + encodedLength
            do
              let (parts, afterParts) ← readEncodedParts vals stop start
              if afterParts != stop then none
              else
                go stop n (requests.push ({ parts := parts, strict := strictWord == 1 } : MRRequest))
  termination_by remaining
  go cursor count (Array.mkEmpty count)

-- @describe word ParserProofs.Runtime.MavenRequests.run
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 1 then ⟨0, 0⟩
  else
    let requestCount := (vals.getD 0 0).toNat
    if requestCount == 0 then ⟨0, 0⟩
    else
      match readRequests vals 1 requestCount count with
      | none => ⟨0, 0⟩
      | some (requests, afterRequests) =>
        if afterRequests != count then ⟨0, 0⟩
        else
          match mrSelect requests with
          | none => ⟨0, 0⟩
          | some position => ⟨1, position.toUInt64⟩

end ParserProofs.Runtime.MavenRequests

/-
Record-shaped Maven version comparison for the generated scan binding.
Input is `[leftWordCount, left words..., rightWordCount, right words...]` where
each side is the original part encoding (zero header and a number, or a byte
count and its UTF-8 bytes). The comparison outcome is the fixed output
(0 = lt, 1 = eq, 2 = gt); malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.MavenVersion

open ParserProofs.MavenVersion

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  comparison : UInt64

-- @describe word ParserProofs.Runtime.MavenVersion.run
def run (input : Input) : Result :=
  let decoded : Option (List Part × List Part) := do
    let vals := input.words
    let leftStop := 1 + (← vals[0]?).toNat
    let rightCount := (← vals[leftStop]?).toNat
    guard (vals.size == leftStop + 1 + rightCount)
    let (leftParts, _) ← readEncodedParts vals leftStop 1
    let (rightParts, _) ← readEncodedParts vals vals.size (leftStop + 1)
    pure (leftParts, rightParts)
  match decoded with
  | none => ⟨0, 0⟩
  | some (leftParts, rightParts) =>
    ⟨1, match compareVersion leftParts rightParts with
      | .lt => 0
      | .eq => 1
      | .gt => 2⟩

end ParserProofs.Runtime.MavenVersion

/-
Byte-array Maven version encoding for the generated word binding.
The input is the raw UTF-8 spelling; output words use the comparator's
self-delimiting part encoding (zero plus a numeric value, or a byte count
followed by lowercase NFC UTF-8 bytes).
-/

namespace ParserProofs.Runtime.MavenVersionScan

open ParserProofs.MavenVersion

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.MavenVersionScan.run
def run (input : ScanInput) : ScanResult :=
  match String.fromUTF8? input.bytes with
  | some version => ⟨((encodedVersionWords version).map UInt64.ofNat).toArray⟩
  | none => ⟨#[]⟩

end ParserProofs.Runtime.MavenVersionScan
