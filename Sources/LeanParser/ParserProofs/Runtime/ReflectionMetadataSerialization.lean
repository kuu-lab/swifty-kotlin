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

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

private def packBytesLoop (remaining : List UInt8) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if remaining.isEmpty then
      acc
    else
      packBytesLoop (remaining.drop 8) (acc.push (packChunk (remaining.take 8))) fuel

private def packBytesByOffset (bytes : List UInt8) (offset : Nat) (acc : Array UInt64) :
    Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if offset < bytes.length then
      let chunk := (bytes.drop offset).take 8
      packBytesByOffset bytes (offset + 8) (acc.push (packChunk chunk)) fuel
    else
      acc

private theorem packBytesLoop_eq_byOffset
    (bytes : List UInt8) (offset : Nat) (acc : Array UInt64) (fuel : Nat) :
    packBytesLoop (bytes.drop offset) acc fuel = packBytesByOffset bytes offset acc fuel := by
  induction fuel generalizing offset acc with
  | zero => rfl
  | succ fuel ih =>
    simp only [packBytesLoop, packBytesByOffset, List.isEmpty_iff, List.drop_eq_nil_iff]
    by_cases h : offset < bytes.length
    · simp only [if_pos h, if_neg (Nat.not_le_of_lt h), List.drop_drop]
      exact ih _ _
    · simp only [if_neg h, if_pos (Nat.le_of_not_gt h)]

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let byteCount := bytes.length
  #[UInt64.ofNat byteCount] ++ packBytesLoop bytes #[] (byteCount / 8 + 1)

theorem packOutput_eq_byOffset (bytes : List UInt8) :
    packOutput bytes =
      #[UInt64.ofNat bytes.length] ++ packBytesByOffset bytes 0 #[] (bytes.length / 8 + 1) := by
  simpa only [packOutput, List.drop_zero] using
    congrArg (#[UInt64.ofNat bytes.length] ++ ·)
      (packBytesLoop_eq_byOffset bytes 0 #[] (bytes.length / 8 + 1))

def run (input : ScanInput) : ScanResult :=
  let encoded :=
    match rmParseInput input.recordCount.toNat input.bytes.toList with
    | some records => rmSerialize records
    | none => []
  ⟨packOutput encoded⟩

end ParserProofs.Runtime.ReflectionMetadataSerialization
