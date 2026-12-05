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

private def packChunkAndRest (bytes : List UInt8) : UInt64 × List UInt8 :=
  go bytes 0 0 8
where
  go (remaining : List UInt8) (offset accumulated : Nat) : Nat → UInt64 × List UInt8
    | 0 => (UInt64.ofNat accumulated, remaining)
    | fuel + 1 =>
      match remaining with
      | [] => (UInt64.ofNat accumulated, [])
      | byte :: rest =>
        go rest (offset + 1) (accumulated + byte.toNat * 256 ^ offset) fuel

def packBytesLoop (bytes : List UInt8) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    match bytes with
    | [] => acc
    | _ :: _ =>
      let (word, remaining) := packChunkAndRest bytes
      packBytesLoop remaining (acc.push word) fuel

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let packed := packBytesLoop bytes #[] (bytes.length / 8 + 1)
  #[UInt64.ofNat bytes.length] ++ packed

theorem packOutput_preserves_little_endian_bytes :
    packOutput [1, 2, 3, 4, 5, 6, 7, 8, 9] =
      #[UInt64.ofNat 9, UInt64.ofNat 0x0807060504030201, UInt64.ofNat 9] := by
  native_decide

theorem packOutput_exact_chunk :
    packOutput [1, 2, 3, 4, 5, 6, 7, 8] =
      #[UInt64.ofNat 8, UInt64.ofNat 0x0807060504030201] := by
  native_decide

def run (input : ScanInput) : ScanResult :=
  let encoded :=
    match rmParseInput input.recordCount.toNat input.bytes.toList with
    | some records => rmSerialize records
    | none => []
  ⟨packOutput encoded⟩

end ParserProofs.Runtime.ReflectionMetadataSerialization
