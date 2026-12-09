/-
Record-shaped Lombok accessor-name planning for the generated scan binding.
The output word array is a byte count followed by little-endian packed output bytes.
-/
import ParserProofs.LombokAccessorNames

namespace ParserProofs.Runtime.LombokAccessorNames

open ParserProofs.LombokAccessorNames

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

def u64Bytes (value : Nat) : List UInt8 :=
  List.ofFn fun index : Fin 8 => UInt8.ofNat ((value / 256 ^ index.val) % 256)

def stringFrame (text : String) : List UInt8 :=
  let bytes := text.toUTF8.toList
  u64Bytes bytes.length ++ bytes

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match parseInput input.bytes.toList with
  | none => ⟨packOutput [0]⟩
  | some planInput =>
    let baseName := stripPrefixes planInput.propertyName planInput.prefixes
    let getter := makeGetterName baseName planInput.isBoolean planInput.fluent planInput.noIsPrefix
    let setter := makeSetterName baseName planInput.fluent
    ⟨packOutput ([1] ++ stringFrame baseName ++ stringFrame getter ++ stringFrame setter)⟩

end ParserProofs.Runtime.LombokAccessorNames
