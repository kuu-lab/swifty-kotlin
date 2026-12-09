/-
Record-shaped ordered Lombok config evaluation for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/
import ParserProofs.LombokConfig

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

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨packOutput [0]⟩
  | some files => ⟨packOutput (encodeConfig (evaluate files))⟩

end ParserProofs.Runtime.LombokConfig
