import ParserProofs.LombokPlans
import Std.Data.HashSet.Basic
import ParserProofs.Runtime.DescriptionTransport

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

private def parseInputBytes (bytes : ByteArray) : Option AccessorInput := do
  let (propertyName, afterName) ← ParserProofs.Runtime.DescriptionTransport.readString bytes 0
  let (prefixCount, afterCount) ← ParserProofs.Runtime.DescriptionTransport.readU64 bytes afterName
  let (prefixes, afterPrefixes) ←
    ParserProofs.Runtime.DescriptionTransport.readStrings bytes afterCount prefixCount
  let (isBoolean, afterBoolean) ←
    ParserProofs.Runtime.DescriptionTransport.readByteBool bytes afterPrefixes
  let (fluent, afterFluent) ←
    ParserProofs.Runtime.DescriptionTransport.readByteBool bytes afterBoolean
  let (noIsPrefix, finish) ←
    ParserProofs.Runtime.DescriptionTransport.readByteBool bytes afterFluent
  if finish == bytes.size then
    some ⟨propertyName, prefixes, isBoolean, fluent, noIsPrefix⟩
  else
    none

-- @describe word ParserProofs.Runtime.LombokAccessorNames.run
def run (input : ScanInput) : ScanResult :=
  match parseInputBytes input.bytes with
  | none => ⟨ParserProofs.Runtime.DescriptionTransport.packByteArray (ByteArray.empty.push 0)⟩
  | some planInput =>
    let baseName := stripPrefixes planInput.propertyName planInput.prefixes
    let getter := makeGetterName baseName planInput.isBoolean planInput.fluent planInput.noIsPrefix
    let setter := makeSetterName baseName planInput.fluent
    let out := ByteArray.empty.push 1
    let out := ParserProofs.Runtime.DescriptionTransport.pushStringFrame out baseName
    let out := ParserProofs.Runtime.DescriptionTransport.pushStringFrame out getter
    let out := ParserProofs.Runtime.DescriptionTransport.pushStringFrame out setter
    ⟨ParserProofs.Runtime.DescriptionTransport.packByteArray out⟩

end ParserProofs.Runtime.LombokAccessorNames

/-
Record-shaped ordered Lombok config evaluation for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/

namespace ParserProofs.Runtime.LombokConfig

open ParserProofs.LombokConfig
open ParserProofs.Runtime.DescriptionTransport
  (readU64 readString readStrings pushU64LE pushStringFrame packByteArray)

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def boolByte (value : Bool) : UInt8 :=
  if value then 1 else 0

def encodeConfig (config : Config) : ByteArray :=
  let out := ByteArray.mk #[
    1,
    boolByte config.accessorsFluent,
    boolByte config.accessorsChain,
    boolByte config.getterNoIsPrefix,
    boolByte config.toStringIncludeFieldNames,
    boolByte config.toStringOnlyExplicitlyIncluded,
    boolByte config.equalsOnlyExplicitlyIncluded,
    boolByte config.logFieldIsStatic
  ]
  let out := pushU64LE out config.accessorsPrefix.length
  let out := config.accessorsPrefix.foldl pushStringFrame out
  let out := pushStringFrame out config.builderClassName
  pushStringFrame out config.logFieldName

def readFiles (bytes : ByteArray) (pos : Nat) : Nat → Option (List (List String) × Nat)
  | 0 => some ([], pos)
  | count + 1 => do
    let (lineCount, afterCount) ← readU64 bytes pos
    let (lines, afterLines) ← readStrings bytes afterCount lineCount
    let (files, finish) ← readFiles bytes afterLines count
    some (lines :: files, finish)

def parseInput (bytes : ByteArray) : Option (List (List String)) := do
  let (fileCount, afterCount) ← readU64 bytes 0
  let (files, finish) ← readFiles bytes afterCount fileCount
  if finish == bytes.size then some files else none

-- @describe word ParserProofs.Runtime.LombokConfig.run
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes with
  | none => ⟨packByteArray (ByteArray.empty.push 0)⟩
  | some files => ⟨packByteArray (encodeConfig (evaluate files))⟩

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
