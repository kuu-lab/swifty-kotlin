import ParserProofs.KotlinMetadata
import Init.Data.ByteArray.Basic

namespace ParserProofs.Runtime.KotlinMetadataFFI

@[extern "kswiftk_lean_kotlin_metadata_read_unit"]
opaque readUnit (input index : USize) : UInt16

@[export kswiftk_lean_kotlin_metadata_compute]
def compute (input count : USize) (firstChunkNonempty : Bool) (limit : USize) : Option ByteArray := Id.run do
  let mut reversed := []
  for index in [:count.toNat] do
    reversed := (readUnit input index.toUSize).toNat :: reversed
  return (KotlinMetadata.decode firstChunkNonempty reversed.reverse limit.toNat).map List.toByteArray

end ParserProofs.Runtime.KotlinMetadataFFI
