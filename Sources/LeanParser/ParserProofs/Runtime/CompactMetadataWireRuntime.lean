import ParserProofs.CompactMetadataWire

set_option warningAsError true

section

/- Original module: CompactMetadataRecordDecodeToEncode. -/

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.CompactMetadataRecordDecode

open ParserProofs.CompactMetadataRecord

structure Input where
  word0 : UInt64
  word1 : UInt64
  word2 : UInt64
  word3 : UInt64
  word4 : UInt64
  word5 : UInt64
  word6 : UInt64
  word7 : UInt64
  word8 : UInt64
  word9 : UInt64
  bodySize : UInt64
  stringCount : UInt32

structure Result where
  valid : Bool
  offset : UInt64
  length : UInt64
  arity : UInt32
  flags : UInt32
  kind : UInt32
  visibility : UInt32
  setterVisibility : UInt64
  fqName : UInt32
  mangledName : UInt32
  receiverOwner : UInt64
  defaultStub : UInt64
  externalName : UInt64
  receiverType : UInt64
  getter : UInt64
  typeParameters : UInt64
  companion : UInt64
  objectInit : UInt64
  companionInit : UInt64
  enumInit : UInt64
  deriving Inhabited

def decode (input : Input) : Option Result := do
  let wireKind := low32 input.word3
  let kind ← kindFromWire wireKind
  let visibility ← visibilityFromWire (high32 input.word3)
  let flags := high32 input.word2
  let setter ← setterFromFlags flags
  if flags >>> 22 != 0 || ((flags >>> 16) &&& 3) == 3 ||
      (((flags >>> 21) &&& 1) != 0 && wireKind != 8) ||
      !bodyRangeValid input.word0 input.word1 input.bodySize then
    none
  else
    let fqName := low32 input.word4
    let mangledName := high32 input.word4
    let receiverOwner := low32 input.word5
    let defaultStub := high32 input.word5
    let externalName := low32 input.word6
    let receiverType := high32 input.word6
    let getter := low32 input.word7
    let typeParameters := high32 input.word7
    let companion := low32 input.word8
    let objectInit := high32 input.word8
    let companionInit := low32 input.word9
    let enumInit := high32 input.word9
    if fqName == 0 ||
        [fqName, mangledName, receiverOwner, defaultStub, externalName, receiverType,
          getter, typeParameters, companion, objectInit, companionInit, enumInit].any
            (· >= input.stringCount) then
      none
    else
      some {
        valid := true
        offset := input.word0
        length := input.word1
        arity := low32 input.word2
        flags := flags
        kind := kind.toUInt32
        visibility := visibility.toUInt32
        setterVisibility := setter
        fqName := fqName
        mangledName := mangledName
        receiverOwner := optionalFromWire receiverOwner
        defaultStub := optionalFromWire defaultStub
        externalName := optionalFromWire externalName
        receiverType := optionalFromWire receiverType
        getter := optionalFromWire getter
        typeParameters := optionalFromWire typeParameters
        companion := optionalFromWire companion
        objectInit := optionalFromWire objectInit
        companionInit := optionalFromWire companionInit
        enumInit := optionalFromWire enumInit
      }

-- @describe word ParserProofs.Runtime.CompactMetadataRecordDecode.run
def run (input : Input) : Result := (decode input).getD default

end ParserProofs.Runtime.CompactMetadataRecordDecode
end

section
namespace ParserProofs.Runtime.CompactMetadataRecordEncode

open ParserProofs.CompactMetadataRecord

structure Input where
  offset : UInt64
  length : UInt64
  arity : UInt32
  flags : UInt32
  kind : UInt32
  visibility : UInt32
  setterVisibility : UInt64
  fqName : UInt32
  mangledName : UInt32
  receiverOwner : UInt64
  defaultStub : UInt64
  externalName : UInt64
  receiverType : UInt64
  getter : UInt64
  typeParameters : UInt64
  companion : UInt64
  objectInit : UInt64
  companionInit : UInt64
  enumInit : UInt64

-- @describe word ParserProofs.Runtime.CompactMetadataRecordEncode.run
def run (input : Input) : WireRecord where
  word0 := input.offset
  word1 := input.length
  word2 := pack input.arity (input.flags ||| setterBits input.setterVisibility)
  word3 := pack (kindToWire input.kind) (visibilityToWire input.visibility)
  word4 := pack input.fqName input.mangledName
  word5 := pack (optionalToWire input.receiverOwner) (optionalToWire input.defaultStub)
  word6 := pack (optionalToWire input.externalName) (optionalToWire input.receiverType)
  word7 := pack (optionalToWire input.getter) (optionalToWire input.typeParameters)
  word8 := pack (optionalToWire input.companion) (optionalToWire input.objectInit)
  word9 := pack (optionalToWire input.companionInit) (optionalToWire input.enumInit)

end ParserProofs.Runtime.CompactMetadataRecordEncode
end

end

section

/- Original module: CompactMetadataStrings. -/

namespace ParserProofs.Runtime.CompactMetadataStrings

open ParserProofs.CompactMetadataStrings

structure ScanInput where
  bytes : ByteArray
  fieldCount : UInt64

structure ScanResult where
  words : Array UInt64

private def readBytes (bytes : ByteArray) (offset : Nat) : Option (ByteArray × Nat) := do
  let start := offset + 4
  guard (start ≤ bytes.size)
  let finish := start + readLength bytes offset
  guard (finish ≤ bytes.size)
  pure (bytes.extract start finish, finish)

-- Input tags encode nil, one UTF-8 spelling, or original UTF-8 followed by the canonical key.
private def readField (bytes : ByteArray) (offset : Nat) : Option (Option Entry × Nat) := do
  match ← bytes[offset]? with
  | 0 => pure (none, offset + 1)
  | 1 =>
    let (utf8, finish) ← readBytes bytes (offset + 1)
    let key ← String.fromUTF8? utf8
    pure (some ⟨key, utf8⟩, finish)
  | 2 =>
    let (utf8, next) ← readBytes bytes (offset + 1)
    let (canonicalUTF8, finish) ← readBytes bytes next
    let key ← String.fromUTF8? canonicalUTF8
    pure (some ⟨key, utf8⟩, finish)
  | _ => none

private def encodeTableFast (table : Table) : ByteArray := Id.run do
  let mut total := 0
  for utf8 in table.entries do
    total := total + 4 + utf8.size
  let mut bytes := ByteArray.emptyWithCapacity total
  for utf8 in table.entries do
    for byte in lengthPrefix utf8.size do
      bytes := bytes.push byte
    for byte in utf8 do
      bytes := bytes.push byte
  return bytes

private def scan (input : ScanInput) : Option (Array UInt64) := do
  let mut table := initial
  let mut indices := #[]
  let mut offset := 0
  for _ in [:input.fieldCount.toNat] do
    let (field, next) ← readField input.bytes offset
    let (index, updated) := intern table field
    table := updated
    indices := indices.push (wireIndex index).toUInt64
    offset := next
  guard (offset == input.bytes.size && table.entries.size < 2^32)
  let bytes := encodeTableFast table
  guard (bytes.size < 2^32)
  let mut words := #[table.entries.size.toUInt64, bytes.size.toUInt64] ++ indices
  for chunk in [:(bytes.size + 7) / 8] do
    let start := chunk * 8
    let mut word : UInt64 := 0
    for index in [:min 8 (bytes.size - start)] do
      word := word ||| (bytes[start + index]!.toUInt64 <<< (index * 8).toUInt64)
    words := words.push word
  pure words

-- @describe word ParserProofs.Runtime.CompactMetadataStrings.run
def run (input : ScanInput) : ScanResult := ⟨(scan input).getD #[]⟩

end ParserProofs.Runtime.CompactMetadataStrings

end
