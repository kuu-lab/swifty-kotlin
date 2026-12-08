/- Byte-array placeholder parser for the generated typed scan binding.
   Packed output bytes are little-endian, with property bytes followed by
   stable-helper bytes. The fixed output fields carry both byte counts. -/
import ParserProofs.EnumConstructorPropertyCall

namespace ParserProofs.Runtime.EnumConstructorPropertyParse

open ParserProofs.EnumConstructorPropertyCall

structure ScanInput where
  bytes : ByteArray
  argumentCount : UInt64
  symbolIsNil : Bool

structure ScanResult where
  valid : Bool
  access : UInt8
  classIDBits : UInt32
  propertyByteCount : UInt64
  helperByteCount : UInt64
  packedBytes : Array UInt64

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

def packBytes (bytes : List UInt8) : Array UInt64 :=
  packBytesLoop bytes 0 #[] (bytes.length / 8 + 1)

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parsePlaceholder input.bytes.toList input.argumentCount.toNat input.symbolIsNil with
  | none => ⟨false, 0, 0, 0, 0, #[]⟩
  | some parsed =>
    let helper := stableHelperName parsed.access parsed.propertyBytes
    let packed := packBytes (parsed.propertyBytes ++ helper)
    ⟨true, accessCode parsed.access, UInt32.ofNat parsed.classIDBits,
      UInt64.ofNat parsed.propertyBytes.length, UInt64.ofNat helper.length, packed⟩

end ParserProofs.Runtime.EnumConstructorPropertyParse
