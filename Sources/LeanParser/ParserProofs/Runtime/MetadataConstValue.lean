import ParserProofs.MetadataConstantEncoding

namespace ParserProofs.Runtime.MetadataConstValue

open ParserProofs.MetadataConstValue

private def fromInput (tag : UInt8) (word : UInt64) (bytes : ByteArray) : Option Value :=
  match tag with
  | 0 => some (.int word.toInt64)
  | 1 => some (.long word.toInt64)
  | 2 => some (.uint word)
  | 3 => some (.ulong word)
  | 4 => some (.float word)
  | 5 => some (.double word)
  | 6 => some (.char word.toUInt32)
  | 7 => some (.bool (word != 0))
  | 8 => (UTF8.validate bytes.data.toList).map .string
  | _ => none

private def toOutput : Value → UInt8 × UInt64 × ByteArray
  | .int value => (0, value.toUInt64, ByteArray.empty)
  | .long value => (1, value.toUInt64, ByteArray.empty)
  | .uint value => (2, value, ByteArray.empty)
  | .ulong value => (3, value, ByteArray.empty)
  | .float bits => (4, bits, ByteArray.empty)
  | .double bits => (5, bits, ByteArray.empty)
  | .char value => (6, value.toUInt64, ByteArray.empty)
  | .bool value => (7, if value then 1 else 0, ByteArray.empty)
  | .string value => (8, 0, byteArray value.val)

def encodeValue (tag : UInt8) (word : UInt64) (bytes : ByteArray) : Option ByteArray :=
  (fromInput tag word bytes).map (byteArray ∘ encode)

def decodeValue (bytes : ByteArray) : Option (UInt8 × UInt64 × ByteArray) :=
  (decode bytes.data.toList).map toOutput

def packBytes (bytes : ByteArray) : Array UInt64 := Id.run do
  let mut words := #[]
  let mut word : UInt64 := 0
  for i in [:bytes.size] do
    word := word ||| (bytes[i]!.toUInt64 <<< UInt64.ofNat (8 * (i % 8)))
    if i % 8 == 7 then
      words := words.push word
      word := 0
  if bytes.size % 8 != 0 then words := words.push word
  return words

end ParserProofs.Runtime.MetadataConstValue

namespace ParserProofs.Runtime.MetadataConstEncode

structure Input where
  bytes : ByteArray
  tag : UInt8
  word : UInt64

structure Result where
  valid : Bool
  byteCount : UInt64
  packedBytes : Array UInt64

-- @describe word ParserProofs.Runtime.MetadataConstEncode.run
def run (input : Input) : Result :=
  match ParserProofs.Runtime.MetadataConstValue.encodeValue input.tag input.word input.bytes with
  | none => ⟨false, 0, #[]⟩
  | some bytes => ⟨true, bytes.size.toUInt64, ParserProofs.Runtime.MetadataConstValue.packBytes bytes⟩

end ParserProofs.Runtime.MetadataConstEncode

namespace ParserProofs.Runtime.MetadataConstDecode

structure Input where
  bytes : ByteArray

structure Result where
  valid : Bool
  tag : UInt8
  word : UInt64
  byteCount : UInt64
  packedBytes : Array UInt64

-- @describe word ParserProofs.Runtime.MetadataConstDecode.run
def run (input : Input) : Result :=
  match ParserProofs.Runtime.MetadataConstValue.decodeValue input.bytes with
  | none => ⟨false, 0, 0, 0, #[]⟩
  | some (tag, word, bytes) =>
    ⟨true, tag, word, bytes.size.toUInt64, ParserProofs.Runtime.MetadataConstValue.packBytes bytes⟩

end ParserProofs.Runtime.MetadataConstDecode
