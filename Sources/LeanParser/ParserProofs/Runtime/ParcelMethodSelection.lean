import ParserProofs.ParcelMethodSelection

namespace ParserProofs.Runtime.ParcelMethodSelection

open ParserProofs.ParcelMethodSelection

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64 (bytes : List UInt8) (pos : Nat) : Nat :=
  ((bytes.drop pos).take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let bytes := input.bytes.toList
  if bytes.length != 24 then
    ⟨#[0]⟩
  else
    ⟨#[UInt64.ofNat (choose (readU64 bytes 0) (readU64 bytes 8) (readU64 bytes 16))]⟩

end ParserProofs.Runtime.ParcelMethodSelection
