/-
Byte-array reflection metadata serialization for the generated word binding.
-/
import ParserProofs.ReflectionMetadataSerialization

namespace ParserProofs.Runtime.ReflectionMetadataSerialization

open ParserProofs.ReflectionMetadataSerialization

structure ScanInput where
  bytes : ByteArray
  recordCount : UInt64

structure ScanResult where
  words : Array UInt64

def packChunk (bytes : Array UInt8) (offset : Nat) : UInt64 :=
  UInt64.ofNat (
    (bytes.getD offset 0).toNat
      + (bytes.getD (offset + 1) 0).toNat * 256
      + (bytes.getD (offset + 2) 0).toNat * 65536
      + (bytes.getD (offset + 3) 0).toNat * 16777216
      + (bytes.getD (offset + 4) 0).toNat * 4294967296
      + (bytes.getD (offset + 5) 0).toNat * 1099511627776
      + (bytes.getD (offset + 6) 0).toNat * 281474976710656
      + (bytes.getD (offset + 7) 0).toNat * 72057594037927936)

def packBytesLoop (bytes : Array UInt8) (offset : Nat) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if offset < bytes.size then
      packBytesLoop bytes (offset + 8) (acc.push (packChunk bytes offset)) fuel
    else
      acc

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let byteCount := bytes.length
  let packed := packBytesLoop bytes.toArray 0 #[] (byteCount / 8 + 1)
  #[UInt64.ofNat byteCount] ++ packed

theorem packOutput_preserves_little_endian_layout :
    packOutput [] = #[0] ∧
    packOutput [1, 2, 3, 4, 5, 6, 7, 8] = #[8, 578437695752307201] ∧
    packOutput [1, 2, 3, 4, 5, 6, 7, 8, 9] = #[9, 578437695752307201, 9] := by
  decide

def run (input : ScanInput) : ScanResult :=
  let encoded :=
    match rmParseInput input.recordCount.toNat input.bytes.toList with
    | some records => rmSerialize records
    | none => []
  ⟨packOutput encoded⟩

end ParserProofs.Runtime.ReflectionMetadataSerialization
