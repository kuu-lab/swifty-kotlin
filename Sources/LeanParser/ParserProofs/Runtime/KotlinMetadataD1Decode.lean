import ParserProofs.KotlinMetadataD1Decode

namespace ParserProofs.Runtime.KotlinMetadataD1Decode

open ParserProofs.KotlinMetadataD1Decode

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) :=
  let head := bytes.take 8
  if head.length != 8 then none
  else
    let value := head.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0
    some (value, bytes.drop 8)

def readUnits : Nat → List UInt8 → Option (List Nat)
  | 0, _ => some []
  | count + 1, bytes =>
    match readU64LE bytes with
    | none => none
    | some (unit, rest) =>
      match readUnits count rest with
      | none => none
      | some units => some (unit :: units)

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packBytesLoop (remaining : List UInt8) (acc : Array UInt64) : Nat → Array UInt64
  | 0 => acc
  | fuel + 1 =>
    if remaining.isEmpty then acc
    else packBytesLoop (remaining.drop 8) (acc.push (packChunk (remaining.take 8))) fuel

def packOutput (bytes : List UInt8) : Array UInt64 :=
  let packed := packBytesLoop bytes #[] (bytes.length / 8 + 1)
  #[UInt64.ofNat bytes.length] ++ packed

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let encoded :=
    match readU64LE input.bytes.toList with
    | some (count, rest) =>
      match readUnits count rest with
      | some units => decodeUnits units
      | none => []
    | none => []
  ⟨packOutput encoded⟩

end ParserProofs.Runtime.KotlinMetadataD1Decode
