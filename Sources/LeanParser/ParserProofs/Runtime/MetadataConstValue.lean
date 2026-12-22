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

@[export kswiftk_lean_metadata_const_encode]
def encodeValue (tag : UInt8) (word : UInt64) (bytes : ByteArray) : Option ByteArray :=
  (fromInput tag word bytes).map (byteArray ∘ encode)

@[export kswiftk_lean_metadata_const_decode]
def decodeValue (bytes : ByteArray) : Option (UInt8 × UInt64 × ByteArray) :=
  (decode bytes.data.toList).map toOutput

end ParserProofs.Runtime.MetadataConstValue
