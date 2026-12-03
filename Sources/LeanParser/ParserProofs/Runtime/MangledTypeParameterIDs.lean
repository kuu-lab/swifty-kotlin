/-
Record-shaped mangled type-parameter canonicalization for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/
import ParserProofs.MangledTypeParameterIDs

namespace ParserProofs.Runtime.MangledTypeParameterIDs

open ParserProofs.MangledTypeParameterIDs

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

def run (input : ScanInput) : ScanResult :=
  ⟨packOutput (canonicalizeBytes input.bytes.toList)⟩

end ParserProofs.Runtime.MangledTypeParameterIDs
