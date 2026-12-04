/-
Byte-array Android XML attribute ordering for the generated word binding.
Input framing is two little-endian u64 length-prefixed UTF-8 keys.
-/
import ParserProofs.AndroidXMLAttributeOrder

set_option warningAsError true

namespace ParserProofs.Runtime.AndroidXMLAttributeOrder

open ParserProofs.AndroidXMLAttributeOrder

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def readU64LE (bytes : List UInt8) : Nat :=
  (bytes.take 8).zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0

def parseKeys (bytes : List UInt8) : Option (List UInt8 × List UInt8) :=
  if bytes.length < 8 then
    none
  else
    let leftLength := readU64LE bytes
    let afterLeftLength := bytes.drop 8
    if afterLeftLength.length < leftLength then
      none
    else
      let left := afterLeftLength.take leftLength
      let afterLeft := afterLeftLength.drop leftLength
      if afterLeft.length < 8 then
        none
      else
        let rightLength := readU64LE afterLeft
        let right := afterLeft.drop 8
        if right.length != rightLength then none else some (left, right)

def run (input : ScanInput) : ScanResult :=
  match parseKeys input.bytes.toList with
  | some (left, right) => ⟨#[if attributeBefore left right then 1 else 0]⟩
  | none => ⟨#[0]⟩

end ParserProofs.Runtime.AndroidXMLAttributeOrder
