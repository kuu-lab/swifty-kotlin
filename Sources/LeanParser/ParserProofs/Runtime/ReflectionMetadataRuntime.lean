import ParserProofs.GeneratedEnumCodes
import ParserProofs.ReflectionMetadata
import Std.Data.HashMap.Basic
import Std.Data.HashSet.Basic
import Batteries.Data.List.Basic

namespace ParserProofs.Runtime.CompactIndexScalarDecode

structure Result where
  bits : UInt64

-- @describe word ParserProofs.Runtime.CompactIndexScalarDecode.run
def run (input : CompactIndexScalarCodec.Bytes) : Result :=
  ⟨CompactIndexScalarCodec.decode input⟩

end ParserProofs.Runtime.CompactIndexScalarDecode

namespace ParserProofs.Runtime.CompactIndexScalarEncode

structure Input where
  bits : UInt64

-- @describe word ParserProofs.Runtime.CompactIndexScalarEncode.run
def run (input : Input) : CompactIndexScalarCodec.Bytes :=
  CompactIndexScalarCodec.encode input.bits

end ParserProofs.Runtime.CompactIndexScalarEncode

/-
Record-shaped compact metadata index scan for the generated scan binding.
Input words are the bytes of one compact v3 metadata index. A successful
result emits the record/string counts, table/body starts, and the flattened
string ranges in the trailing array; malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.CompactMetadataIndex

open ParserProofs.CompactMetadataIndex

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  recordCount : UInt64
  stringCount : UInt64
  tableStart : UInt64
  bodyStart : UInt64
  stringRanges : Array UInt64

private def rangeWordsRev : List StringRange → List UInt64 → List UInt64
  | [], acc => acc.reverse
  | range :: rest, acc =>
    rangeWordsRev rest (UInt64.ofNat range.finish :: UInt64.ofNat range.start :: acc)

private def rangeWords (ranges : List StringRange) : List UInt64 :=
  rangeWordsRev ranges []

-- @describe word ParserProofs.Runtime.CompactMetadataIndex.run
def run (input : Input) : Result :=
  let scanInput : ParserProofs.CompactMetadataIndex.Input :=
    ⟨input.words.size, fun index => (input.words.getD index 0).toNat⟩
  match scan scanInput with
  | some result =>
    ⟨1, UInt64.ofNat result.recordCount, UInt64.ofNat result.stringCount,
      UInt64.ofNat result.tableStart, UInt64.ofNat result.bodyStart,
      (rangeWords result.stringRanges).toArray⟩
  | none =>
    ⟨0, 0, 0, 0, 0, #[]⟩

end ParserProofs.Runtime.CompactMetadataIndex

/-
Record-shaped callee entry key composition for the generated word binding.
-/

namespace ParserProofs.Runtime.ExternalCalleeEntryKey

structure Input where
  rawKey : UInt64
  canonicalStringLengthKey : UInt64
  kind : UInt64
  argumentCount : UInt64

structure Result where
  key : UInt64

-- @describe word ParserProofs.Runtime.ExternalCalleeEntryKey.run
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (ParserProofs.ExternalCalleeNames.effectiveEntryKey input.rawKey.toNat
    input.canonicalStringLengthKey.toNat (ParserProofs.ExternalCalleeNames.decodeCalleeKind input.kind)
    input.argumentCount.toNat)⟩


end ParserProofs.Runtime.ExternalCalleeEntryKey

/-
Record-shaped callee primitive alias decision for the generated scalar binding.
-/

namespace ParserProofs.Runtime.ExternalCalleeNames

structure AliasInput where
  kind : ParserProofs.ExternalCalleeNames.CalleeKind
  hasValidResolvedSymbol : Bool

structure AliasResult where
  alias : ParserProofs.ExternalCalleeNames.PrimitiveAlias

-- @describe scalar ParserProofs.Runtime.ExternalCalleeNames.run
def run (input : AliasInput) : AliasResult :=
  ⟨ParserProofs.ExternalCalleeNames.primitiveAlias input.kind input.hasValidResolvedSymbol⟩

end ParserProofs.Runtime.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.Runtime.ExternalCalleeNamesFFI

open ParserProofs.ExternalCalleeNames

@[export kswiftk_lean_parser_callee_entry_key]
def entryKeyFrom (rawKey canonicalStringLengthKey kind argumentCount : UInt64) : UInt64 :=
  UInt64.ofNat (effectiveEntryKey rawKey.toNat canonicalStringLengthKey.toNat
    (decodeCalleeKind kind) argumentCount.toNat)


@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  pairs : Array UInt64

/- Input rows are (raw key, callee kind, argument count) for direct calls only.
   Key 0 is reserved for the canonical string-length name.
   Output rows are (effective key, maximum argument count) in arbitrary order. -/
private def argumentCounts (total : Nat) (wordAt : Nat → UInt64) : Option (Std.HashMap Nat Nat) := do
  guard (total % 3 == 0)
  let mut maxima : Std.HashMap Nat Nat := {}
  for row in [:total / 3] do
    let offset := row * 3
    let rawKey := (wordAt offset).toNat
    let kind := decodeCalleeKind (wordAt (offset + 1))
    let argumentCount := (wordAt (offset + 2)).toNat
    maxima := recordArgumentCount maxima rawKey 0 kind argumentCount
  return maxima

-- @describe word ParserProofs.Runtime.ExternalCalleeNamesFFI.run
def run (input : Input) : Result := Id.run do
  let some maxima := argumentCounts input.words.size (fun index => input.words.getD index 0)
    | return ⟨false, #[]⟩
  let mut pairs := #[]
  for (key, count) in maxima do
    pairs := (pairs.push (UInt64.ofNat key)).push (UInt64.ofNat count)
  return ⟨true, pairs⟩

@[export kswiftk_lean_callee_max_argument_counts_compute]
def computeMaxArgumentCounts (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let some maxima := argumentCounts inputCount.toNat (fun index => readInput context index.toUInt64)
    | throw (IO.userError "External callee argument counts expects complete call rows")
  let mut written : UInt64 := 0
  for (key, count) in maxima do
    writeOutput context written (UInt64.ofNat key)
    writeOutput context (written + 1) (UInt64.ofNat count)
    written := written + 2
  return written

end ParserProofs.Runtime.ExternalCalleeNamesFFI

/-
Record-shaped external physical-signature resolution for the generated scan
binding. Input is `[parameterCount, hasRuntimeSpec, abiParameterCountMatches,
isRawNumericComparisonHelper, appendThrownChannel, returnConversionLSA,
returnFallbackLSA, returnABIKind, (logicalStringAggregate, isVararg, abiKind)...]`;
the trailing array reproduces the original encoding. Malformed input reports
valid = 0.
-/

namespace ParserProofs.Runtime.ExternalPhysicalSignature

open ParserProofs.ExternalPhysicalSignature

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def decodeABI (word : UInt64) : ABIKind :=
  if word == 1 then .handle
  else if word == 2 then .intptr
  else .other

private def encodeResolution : TypeResolution → UInt64
  | .original => 0
  | .any => 1
  | .int => 2

private def encodePhysical : PhysicalKind → UInt64
  | .word => 0
  | .stringAggregate => 1
  | .outPointer => 2

-- @describe word ParserProofs.Runtime.ExternalPhysicalSignature.run
def run (input : Input) : Result :=
  let values := input.words
  if values.size < 8 then ⟨0, #[]⟩
  else
    let inputAt := fun index => values.getD index 0
    let boolAt := fun index => inputAt index != 0
    let parameterCount := (inputAt 0).toNat
    if values.size != 8 + 3 * parameterCount then ⟨0, #[]⟩
    else
      let parameters := (List.range parameterCount).map fun index =>
        let base := 8 + index * 3
        ({ logicalStringAggregate := boolAt base,
           isVararg := boolAt (base + 1),
           abiKind := decodeABI (inputAt (base + 2)) } : ParameterInput)
      let sigInput : SignatureInput := {
        parameters := parameters,
        hasRuntimeSpec := boolAt 1,
        abiParameterCountMatches := boolAt 2,
        isRawNumericComparisonHelper := boolAt 3,
        appendThrownChannel := boolAt 4,
        returnConversionLogicalStringAggregate := boolAt 5,
        returnFallbackLogicalStringAggregate := boolAt 6,
        returnABIKind := decodeABI (inputAt 7)
      }
      let physical := physicalParameters sigInput
      let resolutions := parameters.map (resolveParameter sigInput)
      ⟨1, (([UInt64.ofNat physical.length,
        encodeResolution (resolveReturn sigInput),
        encodePhysical (physicalReturn sigInput)]
          ++ physical.map encodePhysical
          ++ resolutions.map encodeResolution) : List UInt64).toArray⟩

end ParserProofs.Runtime.ExternalPhysicalSignature

/-
Typed word transport for KClass ancestor registration planning. The flat input
keeps only Sema facts; traversal state, edge eligibility, ordering, missing-node
requests, and the resulting activation script are owned by the proof module.
-/

namespace ParserProofs.Runtime.KClassAncestorRegistration

open ParserProofs.KClassAncestorRegistration

structure ScanInput where
  values : Array UInt64

structure ScanResult where
  valid : UInt8
  status : UInt8
  needed : UInt64
  words : Array UInt64

private def wordAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private def decodeSymbols (values : Array UInt64) : Nat → Nat → List Nat → Option (List Nat × Nat)
  | 0, cursor, reversed => some (reversed.reverse, cursor)
  | count + 1, cursor, reversed =>
    if cursor < values.size then
      decodeSymbols values count (cursor + 1) ((wordAt values cursor).toNat :: reversed)
    else
      none

private def decodeEdges (values : Array UInt64) : Nat → Nat → List Edge → Option (List Edge × Nat)
  | 0, cursor, reversed => some (reversed.reverse, cursor)
  | count + 1, cursor, reversed =>
    if cursor + 1 < values.size then
      let edge := Edge.mk (wordAt values cursor).toNat (wordAt values (cursor + 1))
      decodeEdges values count (cursor + 2) (edge :: reversed)
    else
      none

private def decodeNodes (values : Array UInt64) : Nat → Nat → List ClassNode → Option (List ClassNode × Nat)
  | 0, cursor, reversed => some (reversed.reverse, cursor)
  | count + 1, cursor, reversed =>
    if cursor + 3 < values.size then
      let symbol := (wordAt values cursor).toNat
      let validWord := wordAt values (cursor + 1)
      let sealedWord := wordAt values (cursor + 2)
      let superCount := (wordAt values (cursor + 3)).toNat
      if validWord != 0 && validWord != 1 || sealedWord != 0 && sealedWord != 1 then
        none
      else do
        let (supers, afterSupers) ← decodeEdges values superCount (cursor + 4) []
        if afterSupers >= values.size then
          none
        else
          let sealedCount := (wordAt values afterSupers).toNat
          do
            let (sealeds, afterSealeds) ← decodeEdges values sealedCount (afterSupers + 1) []
            let node := ClassNode.mk symbol (validWord == 1) (sealedWord == 1) supers sealeds
            decodeNodes values count afterSealeds (node :: reversed)
    else
      none

private def duplicates (values : List Nat) : Bool := Id.run do
  let mut seen : Std.HashSet Nat := {}
  for value in values do
    if seen.contains value then return true
    seen := seen.insert value
  return false

private structure TransportInput where
  mode : RootMode
  root : Nat
  initialVisited : List Nat
  nodes : List ClassNode

private def decodeInput (values : Array UInt64) : Option TransportInput :=
  if values.size < 5 || wordAt values 0 != 1 then
    none
  else
    let mode :=
      if wordAt values 1 == 1 then some RootMode.transitiveOnly
      else if wordAt values 1 == 0 then some RootMode.fullVisit
      else none
    do
      let mode ← mode
      let root := (wordAt values 2).toNat
      let initialCount := (wordAt values 3).toNat
      do
        let (initialVisited, afterInitial) ← decodeSymbols values initialCount 4 []
        if afterInitial >= values.size then
          none
        else
          let nodeCount := (wordAt values afterInitial).toNat
          do
            let (nodes, cursor) ← decodeNodes values nodeCount (afterInitial + 1) []
            if cursor != values.size || duplicates initialVisited ||
                duplicates (nodes.map ClassNode.symbol) then
              none
            else
              some ⟨mode, root, initialVisited, nodes⟩

private def encodeEvents (events : List Event) : Array UInt64 := Id.run do
  let mut words := #[]
  for event in events do
    match event with
    | .enter symbol =>
      words := words.push 1
      words := words.push (UInt64.ofNat symbol)
    | .exit =>
      words := words.push 2
    | .token symbol =>
      words := words.push 3
      words := words.push (UInt64.ofNat symbol)
    | .preMetadata symbol =>
      words := words.push 4
      words := words.push (UInt64.ofNat symbol)
    | .postMetadata symbol =>
      words := words.push 5
      words := words.push (UInt64.ofNat symbol)
    | .sealedEdge parent child =>
      words := words.push 6
      words := words.push (UInt64.ofNat parent)
      words := words.push (UInt64.ofNat child)
  return words

-- @describe word ParserProofs.Runtime.KClassAncestorRegistration.run
def run (input : ScanInput) : ScanResult :=
  match decodeInput input.values with
  | none => ⟨0, 0, 0, #[]⟩
  | some decoded =>
    match plan decoded.nodes decoded.mode decoded.root decoded.initialVisited with
    | .complete events _ =>
      ⟨1, 0, 0, encodeEvents events⟩
    | .needsSymbol symbol =>
      ⟨1, 1, UInt64.ofNat symbol, #[]⟩
    | .fuelExhausted =>
      ⟨1, 2, 0, #[]⟩

end ParserProofs.Runtime.KClassAncestorRegistration

namespace ParserProofs.Runtime.KClassSupertypesJoin

open ParserProofs.KClassSupertypes
open ParserProofs.GeneratedEnumCodes

structure Input where
  bytes : ByteArray
  kindTag : UInt8
  entryCount : UInt64

structure Result where
  valid : Bool
  byteCount : UInt64
  packedBytes : Array UInt64

private def readText (bytes : ByteArray) (start : Nat) : Option (String × Nat) := do
  if start + 8 > bytes.size then return ← none
  let mut length : UInt64 := 0
  for i in [:8] do
    length := length ||| (bytes[start + i]!.toUInt64 <<< UInt64.ofNat (8 * i))
  let stop := start + 8 + length.toNat
  if stop > bytes.size then return ← none
  let text ← String.fromUTF8? (bytes.extract (start + 8) stop)
  return (text, stop)

private def decode (input : Input) : Option String := do
  let kind := if input.kindTag.toNat == symbolKindEnumClass then Kind.enumClass
    else if input.kindTag.toNat == symbolKindAnnotationClass then Kind.annotationClass
    else if input.kindTag.toNat == symbolKindInterface then Kind.interface
    else Kind.other
  let (qualified, next) ← readText input.bytes 0
  let (simple, next) ← readText input.bytes next
  if input.entryCount.toNat > (input.bytes.size - next) / 25 then return ← none
  let mut offset := next
  let mut entries := #[]
  for _ in [:input.entryCount.toNat] do
    let (display, next) ← readText input.bytes offset
    let (key, next) ← readText input.bytes next
    let (prefixText, next) ← readText input.bytes next
    let flag ← input.bytes[next]?
    entries := entries.push {
      display := display
      key := key
      enumPrefixCandidate := prefixText
      isClass := flag != 0
    }
    offset := next + 1
  if offset != input.bytes.size then return ← none
  return joined kind qualified simple entries.toList

-- @describe word ParserProofs.Runtime.KClassSupertypesJoin.run
def run (input : Input) : Result := Id.run do
  let some text := decode input | return ⟨false, 0, #[]⟩
  let bytes := text.toUTF8
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then
    words := words.push word
  return ⟨true, bytes.size.toUInt64, words⟩

end ParserProofs.Runtime.KClassSupertypesJoin

/-
Record-shaped Kotlin metadata UTF-16 chunk decoder for the generated scan binding.
Input words are the UTF-16 units; firstChunkNonempty and limit are fixed
parameters. Output: status (1 success / 0 decode failure) fixed with the
decoded bytes in the trailing array.
-/

namespace ParserProofs.Runtime.KotlinMetadata

structure Input where
  words : Array UInt64
  firstChunkNonempty : UInt64
  limit : UInt64

structure Result where
  status : UInt64
  bytes : Array UInt64

-- @describe word ParserProofs.Runtime.KotlinMetadata.run
def run (input : Input) : Result :=
  let units := input.words.toList.map (·.toNat)
  match ParserProofs.KotlinMetadata.decode (input.firstChunkNonempty != 0) units input.limit.toNat with
  | some bytes => ⟨1, bytes.toArray.map UInt8.toUInt64⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.KotlinMetadata

namespace ParserProofs.Runtime.KotlinMetadataD1Decode

open ParserProofs.KotlinMetadataD1Decode

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  let head := bytes.take 8
  if head.length != 8 then none
  else
    let value := head.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def readUnits : Nat → List UInt8 → Option (List Nat)
  | 0, _ => some []
  | count + 1, bytes => do
    let (unit, rest) ← readU64LE bytes
    let units ← readUnits count rest
    some (unit :: units)

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let packed := ((bytes.toChunks 8).map packChunk).toArray
  #[UInt64.ofNat bytes.length] ++ packed

-- @describe word ParserProofs.Runtime.KotlinMetadataD1Decode.run
def run (input : ScanInput) : ScanResult :=
  let encoded :=
    match readU64LE input.bytes.toList with
    | some (count, rest) =>
      match readUnits count rest with
      | some units => decodeUnits units
      | none => []
    | none => []
  ⟨packOutput encoded⟩

end ParserProofs.Runtime.KotlinMetadataD1Decode

namespace ParserProofs.Runtime.LibraryManifestSchemaFFI

open ParserProofs.LibraryManifestSchema

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def missing : UInt64 := 0xffffffffffffffff

private def readText (read : Nat → UInt64) (count start : Nat) : Except String (Option String × Nat) := do
  if start >= count then throw "missing manifest string length"
  let length := read start
  let first := start + 1
  if length == missing then return (none, first)
  let endIndex := first + length.toNat
  if endIndex > count then throw "truncated manifest string"
  let mut bytes := ByteArray.empty
  for index in [first:endIndex] do
    let word := read index
    if word > 255 then throw "invalid manifest string byte"
    bytes := bytes.push word.toUInt8
  let some text := String.fromUTF8? bytes | throw "invalid manifest UTF-8"
  return (some text, endIndex)

private def textPresence (word : UInt64) : Except String TextPresence :=
  match word with
  | 0 => pure .missing
  | 1 => pure .empty
  | 2 => pure .nonempty
  | _ => throw "invalid manifest text presence"

private def profileCode : Profile → UInt64
  | .full => 0
  | .minimal => 1

private def diagnosticCode : Diagnostic → UInt64
  | .missingFormatVersion => 1
  | .unsupportedFormatVersion => 2
  | .missingModuleName => 3
  | .emptyModuleName => 4
  | .missingLanguageVersion => 5
  | .unsupportedLanguageVersion => 6
  | .missingLibraryTarget => 7
  | .missingStdlibTarget => 8
  | .targetMismatch => 9
  | .wrongStdlibKind => 10
  | .unknownStdlibProfile => 11
  | .missingStdlibHash => 12
  | .stdlibHashMismatch => 13
  | .emptyCompilerVersion => 14

/-- The output starts with a status (0: needs hash, 1: rejected, 2: accepted)
    and a profile code, followed by diagnostics encoded as (code * 2 + isError). -/
private def words (read : Nat → UInt64) (inputCount : Nat) : Except String (Option (Array UInt64)) := do
  if inputCount < 12 then return none
  let isStdlib := read 0
  let hasFormat := read 1
  let format := read 2
  if isStdlib > 1 || hasFormat > 1 then return none
  let moduleName ← textPresence (read 3)
  let compilerVersion ← textPresence (read 4)
  let (languageVersion, index) ← readText read inputCount 5
  let (target, index) ← readText read inputCount index
  let (libraryKind, index) ← readText read inputCount index
  let (stdlibProfile, index) ← readText read inputCount index
  let (stdlibHash, index) ← readText read inputCount index
  let (currentTarget, index) ← readText read inputCount index
  let (bundledHash, index) ← readText read inputCount index
  if index != inputCount then return none
  let some currentTarget := currentTarget | return none
  let manifest : Manifest := {
    formatVersion := if hasFormat == 1 then some format else none
    moduleName, compilerVersion, languageVersion, target, libraryKind, stdlibProfile, stdlibHash
  }
  match plan manifest currentTarget (isStdlib == 1) bundledHash with
  | .needsHash profile =>
    return some #[0, profileCode profile]
  | .complete profile diagnostics =>
    let encoded := diagnostics.map fun diagnostic =>
      2 * diagnosticCode diagnostic + (if diagnostic.isError then 1 else 0)
    return some (([if accepted diagnostics then 2 else 1, profileCode profile] ++ encoded).toArray)

@[export kswiftk_lean_library_manifest_schema_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  match words (fun index => readInput context index.toUInt64) inputCount.toNat with
  | .error message => throw (IO.userError message)
  | .ok none => return missing
  | .ok (some result) =>
    for index in [:result.size] do
      writeOutput context index.toUInt64 (result[index]?.getD 0)
    return result.size.toUInt64

structure ScanInput where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

-- @describe word ParserProofs.Runtime.LibraryManifestSchemaFFI.run
def run (input : ScanInput) : Result :=
  match words (fun index => input.words[index]?.getD missing) input.words.size with
  | .ok (some result) => ⟨true, result⟩
  | _ => ⟨false, #[]⟩

end ParserProofs.Runtime.LibraryManifestSchemaFFI

/-
Byte-array reflection metadata serialization for the generated word binding.
-/

set_option warningAsError true

namespace ParserProofs.Runtime.ReflectionMetadataSerialization

open ParserProofs.ReflectionMetadataSerialization

structure ScanInput where
  bytes : ByteArray
  recordCount : UInt64

structure ScanResult where
  words : Array UInt64

private structure ByteKey where
  bytes : ByteArray

private instance : BEq ByteKey where
  beq a b :=
    if a.bytes.size != b.bytes.size then
      false
    else
      Id.run do
        for i in [0:a.bytes.size] do
          if a.bytes.get! i != b.bytes.get! i then
            return false
        return true

private instance : Hashable ByteKey where
  hash key :=
    Id.run do
      let mut h : UInt64 := 14695981039346656037
      for i in [0:key.bytes.size] do
        h := (h ^^^ (key.bytes.get! i).toUInt64) * 1099511628211
      return h

private structure EncodedRecord where
  kind : UInt8
  flags : UInt8
  arity : UInt32
  fqNameIndex : UInt32
  simpleNameIndex : UInt32
  superNameIndex : UInt32
  fieldCount : UInt32
  instanceSizeWords : UInt32

private def readU32LE (bytes : ByteArray) (offset : Nat) : Nat :=
  (bytes.get! offset).toNat +
  (bytes.get! (offset + 1)).toNat * 256 +
  (bytes.get! (offset + 2)).toNat * 65536 +
  (bytes.get! (offset + 3)).toNat * 16777216

private def readU64LE (bytes : ByteArray) (offset : Nat) : UInt64 :=
  (bytes.get! offset).toUInt64 |||
  ((bytes.get! (offset + 1)).toUInt64 <<< 8) |||
  ((bytes.get! (offset + 2)).toUInt64 <<< 16) |||
  ((bytes.get! (offset + 3)).toUInt64 <<< 24) |||
  ((bytes.get! (offset + 4)).toUInt64 <<< 32) |||
  ((bytes.get! (offset + 5)).toUInt64 <<< 40) |||
  ((bytes.get! (offset + 6)).toUInt64 <<< 48) |||
  ((bytes.get! (offset + 7)).toUInt64 <<< 56)

private def pushU16LE (out : ByteArray) (value : UInt32) : ByteArray :=
  let out := out.push (UInt8.ofNat (value.toNat &&& 0xFF))
  out.push (UInt8.ofNat ((value.toNat >>> 8) &&& 0xFF))

private def pushU32LE (out : ByteArray) (value : UInt32) : ByteArray :=
  let n := value.toNat
  let out := out.push (UInt8.ofNat (n &&& 0xFF))
  let out := out.push (UInt8.ofNat ((n >>> 8) &&& 0xFF))
  let out := out.push (UInt8.ofNat ((n >>> 16) &&& 0xFF))
  out.push (UInt8.ofNat ((n >>> 24) &&& 0xFF))

private def pushByteArray (out : ByteArray) (src : ByteArray) : ByteArray := Id.run do
  let mut acc := out
  for i in [0:src.size] do
    acc := acc.push (src.get! i)
  return acc

private def extractSimpleName (fq : ByteArray) : ByteArray := Id.run do
  let mut endIdx := fq.size
  while endIdx > 0 && fq.get! (endIdx - 1) == rmDot do
    endIdx := endIdx - 1
  if endIdx == 0 then
    return fq
  let mut startIdx := endIdx
  while startIdx > 0 && fq.get! (startIdx - 1) != rmDot do
    startIdx := startIdx - 1
  return fq.extract startIdx endIdx

private def saturateU32 (negative : Bool) (magnitude maximum : UInt64) : UInt32 :=
  if negative then 0
  else if magnitude > maximum then maximum.toUInt32
  else magnitude.toUInt32

private def serializeFast (recordCount : Nat) (bytes : ByteArray) : Option ByteArray := Id.run do
  let totalInput := bytes.size
  let mut offset : Nat := 0
  let mut records : Array EncodedRecord := Array.mkEmpty recordCount
  let mut internMap : Std.HashMap ByteKey Nat := {}
  let mut strings : Array ByteArray := #[]
  let mut stringTablePayload : Nat := 0

  for _ in [0:recordCount] do
    if totalInput < offset + 40 then
      return none
    let kind := bytes.get! offset
    let flags := bytes.get! (offset + 1) &&& 0x1F
    let arityNegative := bytes.get! (offset + 2) != 0
    let arityMagnitude := readU64LE bytes (offset + 3)
    let fieldCountPresent := bytes.get! (offset + 11) != 0
    let fieldCountNegative := bytes.get! (offset + 12) != 0
    let fieldCountMagnitude := readU64LE bytes (offset + 13)
    let instanceSizePresent := bytes.get! (offset + 21) != 0
    let instanceSizeNegative := bytes.get! (offset + 22) != 0
    let instanceSizeMagnitude := readU64LE bytes (offset + 23)
    let superPresent := bytes.get! (offset + 31) != 0
    let fqLen := readU32LE bytes (offset + 32)
    let superLen := readU32LE bytes (offset + 36)
    let stringStart := offset + 40
    let superStart := stringStart + fqLen
    let next := superStart + superLen
    if totalInput < next then
      return none

    let fqName := bytes.extract stringStart superStart
    let simpleName := extractSimpleName fqName

    let fqKey : ByteKey := ⟨fqName⟩
    let fqNameIndex ← match internMap[fqKey]? with
      | some idx => pure (UInt32.ofNat idx)
      | none =>
        let idx := strings.size
        internMap := internMap.insert fqKey idx
        strings := strings.push fqName
        stringTablePayload := stringTablePayload + 4 + fqName.size
        pure (UInt32.ofNat idx)

    let simpleKey : ByteKey := ⟨simpleName⟩
    let simpleNameIndex ← match internMap[simpleKey]? with
      | some idx => pure (UInt32.ofNat idx)
      | none =>
        let idx := strings.size
        internMap := internMap.insert simpleKey idx
        strings := strings.push simpleName
        stringTablePayload := stringTablePayload + 4 + simpleName.size
        pure (UInt32.ofNat idx)

    let superNameIndex ← if superPresent then
      let superName := bytes.extract superStart next
      let superKey : ByteKey := ⟨superName⟩
      match internMap[superKey]? with
      | some idx => pure (UInt32.ofNat idx)
      | none =>
        let idx := strings.size
        internMap := internMap.insert superKey idx
        strings := strings.push superName
        stringTablePayload := stringTablePayload + 4 + superName.size
        pure (UInt32.ofNat idx)
    else
      pure (UInt32.ofNat rmSentinel)

    let unsignedArity := saturateU32 arityNegative arityMagnitude 65535
    let fieldCount :=
      if fieldCountPresent then saturateU32 fieldCountNegative fieldCountMagnitude 4294967295
      else UInt32.ofNat rmSentinel
    let instanceSize :=
      if instanceSizePresent then saturateU32 instanceSizeNegative instanceSizeMagnitude 4294967295
      else UInt32.ofNat rmSentinel

    records := records.push {
      kind := kind
      flags := flags
      arity := unsignedArity
      fqNameIndex := fqNameIndex
      simpleNameIndex := simpleNameIndex
      superNameIndex := superNameIndex
      fieldCount := fieldCount
      instanceSizeWords := instanceSize
    }
    offset := next

  if offset != totalInput then
    return none

  let stringTableOffset := rmHeaderSize + rmRecordSize * records.size
  let totalOutputSize := stringTableOffset + 4 + stringTablePayload
  let mut out := ByteArray.emptyWithCapacity totalOutputSize
  out := pushU32LE out (UInt32.ofNat rmMagic)
  out := pushU32LE out (UInt32.ofNat rmVersion)
  out := pushU32LE out (UInt32.ofNat records.size)
  out := pushU32LE out (UInt32.ofNat stringTableOffset)

  for record in records do
    out := out.push record.kind
    out := out.push record.flags
    out := pushU16LE out record.arity
    out := pushU32LE out record.fqNameIndex
    out := pushU32LE out record.simpleNameIndex
    out := pushU32LE out record.superNameIndex
    out := pushU32LE out record.fieldCount
    out := pushU32LE out record.instanceSizeWords

  out := pushU32LE out (UInt32.ofNat strings.size)
  for strBytes in strings do
    out := pushU32LE out (UInt32.ofNat strBytes.size)
    out := pushByteArray out strBytes

  return some out

def packOutput (bytes : ByteArray) : Array UInt64 := Id.run do
  let total := bytes.size
  let wordCount := (total + 7) / 8
  let mut words : Array UInt64 := Array.mkEmpty (wordCount + 1)
  words := words.push (UInt64.ofNat total)
  for w in [0:wordCount] do
    let base := w * 8
    let mut word : UInt64 := 0
    for b in [0:8] do
      let idx := base + b
      if idx < total then
        word := word ||| ((bytes.get! idx).toUInt64 <<< (UInt64.ofNat (b * 8)))
    words := words.push word
  return words

-- @describe word ParserProofs.Runtime.ReflectionMetadataSerialization.run
def run (input : ScanInput) : ScanResult :=
  match serializeFast input.recordCount.toNat input.bytes with
  | some encoded => ⟨packOutput encoded⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.ReflectionMetadataSerialization

/-
Record-shaped signature class-reference scan for the generated binding.
Input is `[byteCount, signature bytes...]`; the trailing array reproduces the
original flattened name encoding. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.SignatureClassRefs

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def uniqueRefsInOrder (refs : List (List UInt8)) : List (List UInt8) := Id.run do
  let mut seen : Std.HashSet (List UInt8) := {}
  let mut reversed := []
  for name in refs do
    if !seen.contains name then
      seen := seen.insert name
      reversed := name :: reversed
  return reversed.reverse

private def flattenRefs (refs : List (List UInt8)) : List UInt64 :=
  let uniqueRefs := uniqueRefsInOrder refs
  UInt64.ofNat uniqueRefs.length :: uniqueRefs.flatMap fun name =>
    UInt64.ofNat name.length :: name.map fun b => UInt64.ofNat b.toNat

-- @describe word ParserProofs.Runtime.SignatureClassRefs.run
def run (input : Input) : Result :=
  let values := input.words.toList
  match values with
  | [] => ⟨0, #[]⟩
  | countCell :: rest =>
    let byteCount := countCell.toNat
    if rest.length != byteCount then ⟨0, #[]⟩
    else
      let bytes := rest.map fun cell => (cell.toNat % 256).toUInt8
      ⟨1, (flattenRefs (ParserProofs.scanAll bytes)).toArray⟩

end ParserProofs.Runtime.SignatureClassRefs
