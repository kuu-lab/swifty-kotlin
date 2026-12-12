import ParserProofs.Lombok
import Std.Data.HashSet

set_option warningAsError true

/-
Record-shaped Lombok accessor-name planning for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/

namespace ParserProofs.Runtime.LombokAccessorNames

open ParserProofs.LombokAccessorNames

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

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

def u64Bytes (value : Nat) : List UInt8 :=
  List.ofFn fun index : Fin 8 => UInt8.ofNat ((value / 256 ^ index.val) % 256)

def stringFrame (text : String) : List UInt8 :=
  let bytes := text.toUTF8.toList
  u64Bytes bytes.length ++ bytes

-- @describe word ParserProofs.Runtime.LombokAccessorNames.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨packOutput [0]⟩
  | some planInput =>
    let baseName := stripPrefixes planInput.propertyName planInput.prefixes
    let getter := makeGetterName baseName planInput.isBoolean planInput.fluent planInput.noIsPrefix
    let setter := makeSetterName baseName planInput.fluent
    ⟨packOutput ([1] ++ stringFrame baseName ++ stringFrame getter ++ stringFrame setter)⟩

end ParserProofs.Runtime.LombokAccessorNames

/-
Record-shaped ordered Lombok config evaluation for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/

namespace ParserProofs.Runtime.LombokConfig

open ParserProofs.LombokConfig

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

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

def u64Bytes (value : Nat) : List UInt8 :=
  List.ofFn fun index : Fin 8 => UInt8.ofNat ((value / 256 ^ index.val) % 256)

def stringFrame (text : String) : List UInt8 :=
  let bytes := text.toUTF8.toList
  u64Bytes bytes.length ++ bytes

def boolByte (value : Bool) : UInt8 :=
  if value then 1 else 0

def encodeConfig (config : Config) : List UInt8 :=
  [1,
    boolByte config.accessorsFluent,
    boolByte config.accessorsChain,
    boolByte config.getterNoIsPrefix,
    boolByte config.toStringIncludeFieldNames,
    boolByte config.toStringOnlyExplicitlyIncluded,
    boolByte config.equalsOnlyExplicitlyIncluded,
    boolByte config.logFieldIsStatic] ++
  u64Bytes config.accessorsPrefix.length ++
  (config.accessorsPrefix.map stringFrame).flatten ++
  stringFrame config.builderClassName ++
  stringFrame config.logFieldName

def byteArrayOf (bytes : List UInt8) : ByteArray :=
  ByteArray.mk bytes.toArray

def stringOfBytes (bytes : List UInt8) : Option String :=
  String.fromUTF8? (byteArrayOf bytes)

def readU64 (bytes : List UInt8) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.length then
    let chunk := (bytes.drop pos).take 8
    some (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0, pos + 8)
  else
    none

def readString (bytes : List UInt8) (pos : Nat) : Option (String × Nat) :=
  match readU64 bytes pos with
  | none => none
  | some (count, afterLength) =>
    if afterLength + count <= bytes.length then
      match stringOfBytes ((bytes.drop afterLength).take count) with
      | some text => some (text, afterLength + count)
      | none => none
    else
      none

def readLines (bytes : List UInt8) (pos : Nat) : Nat → Option (List String × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readString bytes pos with
    | none => none
    | some (line, next) =>
      match readLines bytes next count with
      | none => none
      | some (lines, finish) => some (line :: lines, finish)

def readFiles (bytes : List UInt8) (pos : Nat) : Nat → Option (List (List String) × Nat)
  | 0 => some ([], pos)
  | count + 1 =>
    match readU64 bytes pos with
    | none => none
    | some (lineCount, afterCount) =>
      match readLines bytes afterCount lineCount with
      | none => none
      | some (lines, afterLines) =>
        match readFiles bytes afterLines count with
        | none => none
        | some (files, finish) => some (lines :: files, finish)

def parseInput (bytes : List UInt8) : Option (List (List String)) :=
  match readU64 bytes 0 with
  | none => none
  | some (fileCount, afterCount) =>
    match readFiles bytes afterCount fileCount with
    | none => none
    | some (files, finish) => if finish == bytes.length then some files else none

-- @describe word ParserProofs.Runtime.LombokConfig.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨packOutput [0]⟩
  | some files => ⟨packOutput (encodeConfig (evaluate files))⟩

end ParserProofs.Runtime.LombokConfig

/- Property inclusion index selection for the generated scan binding. -/


namespace ParserProofs.Runtime.LombokPropertySelection

structure ScanInput where
  bytes : ByteArray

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

private structure ParsedProperty where
  name : ByteKey
  includeAnnotated : Bool
  excludeAnnotated : Bool
  valid : Bool

private def readU64LE (bytes : ByteArray) (pos : Nat) : Option (Nat × Nat) :=
  if pos + 8 <= bytes.size then
    let v : Nat :=
      (bytes.get! pos).toNat +
      (bytes.get! (pos + 1)).toNat * 256 +
      (bytes.get! (pos + 2)).toNat * 65536 +
      (bytes.get! (pos + 3)).toNat * 16777216 +
      (bytes.get! (pos + 4)).toNat * 4294967296 +
      (bytes.get! (pos + 5)).toNat * 1099511627776 +
      (bytes.get! (pos + 6)).toNat * 281474976710656 +
      (bytes.get! (pos + 7)).toNat * 72057594037927936
    some (v, pos + 8)
  else
    none

private def readFrame (bytes : ByteArray) (pos : Nat) : Option (ByteKey × Nat) := do
  let (len, start) ← readU64LE bytes pos
  if len <= bytes.size - start then
    return (⟨bytes.extract start (start + len)⟩, start + len)
  else
    none

private def planFast (bytes : ByteArray) : Option (Array UInt64) := Id.run do
  let some (propertyCount, pos0) := readU64LE bytes 0 | return none
  let mut pos := pos0
  let mut properties : Array ParsedProperty := Array.mkEmpty propertyCount
  for _ in [0:propertyCount] do
    let some (name, afterName) := readFrame bytes pos | return none
    if afterName + 3 > bytes.size then
      return none
    properties := properties.push {
      name := name
      includeAnnotated := bytes.get! afterName != 0
      excludeAnnotated := bytes.get! (afterName + 1) != 0
      valid := bytes.get! (afterName + 2) != 0
    }
    pos := afterName + 3

  let some (ofCount, pos1) := readU64LE bytes pos | return none
  pos := pos1
  let mut ofSet : Std.HashSet ByteKey := {}
  for _ in [0:ofCount] do
    let some (name, nextPos) := readFrame bytes pos | return none
    ofSet := ofSet.insert name
    pos := nextPos

  let some (excludedCount, pos2) := readU64LE bytes pos | return none
  pos := pos2
  let mut excludedSet : Std.HashSet ByteKey := {}
  for _ in [0:excludedCount] do
    let some (name, nextPos) := readFrame bytes pos | return none
    excludedSet := excludedSet.insert name
    pos := nextPos

  if pos + 1 != bytes.size then
    return none
  let onlyExplicitlyIncluded := bytes.get! pos != 0

  let hasOfNames := ofCount > 0
  let mut selected : Array UInt64 := #[]
  let mut idx : Nat := 0
  for prop in properties do
    if prop.valid then
      let keep :=
        if hasOfNames then
          ofSet.contains prop.name
        else if excludedSet.contains prop.name || prop.excludeAnnotated then
          false
        else if onlyExplicitlyIncluded then
          prop.includeAnnotated
        else
          true
      if keep then
        selected := selected.push (UInt64.ofNat idx)
    idx := idx + 1

  let mut out : Array UInt64 := Array.mkEmpty (2 + selected.size)
  out := out.push 1
  out := out.push (UInt64.ofNat selected.size)
  for v in selected do
    out := out.push v
  return some out

-- @describe word ParserProofs.Runtime.LombokPropertySelection.run
def run (input : ScanInput) : ScanResult :=
  match planFast input.bytes with
  | none => ⟨#[0]⟩
  | some words => ⟨words⟩

end ParserProofs.Runtime.LombokPropertySelection
