/-
Record-shaped serialization property selection for the generated scan binding.
Input layout: [childCount, per child: eligible, nameId, argCount,
per arg: byteCount, bytes...]. The trailing output reproduces the legacy
encoding: [selCount, per selected: nameId, hasBytes, bytesLen, bytes...].
-/
import ParserProofs.SerializerProperties

namespace ParserProofs.Runtime.SerializerProperties

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  words : Array UInt64

private def readArgs (words : Array UInt64) (start : Nat) : Nat → List (List Nat) × Nat
  | 0 => ([], start)
  | n + 1 =>
    let byteCount := (words[start]!).toNat
    let bytes := (List.range byteCount).map (fun i => (words[start + 1 + i]!).toNat)
    let (rest, next) := readArgs words (start + 1 + byteCount) n
    (bytes :: rest, next)

private def readChildren (words : Array UInt64) : Nat → Nat → List SPChild
  | 0, _ => []
  | n + 1, pos =>
    let eligible := words[pos]! != 0
    let nameId := (words[pos + 1]!).toNat
    let argCount := (words[pos + 2]!).toNat
    let (args, next) := readArgs words (pos + 3) argCount
    ⟨eligible, nameId, args⟩ :: readChildren words n next

private def encodeSelection (sel : SPSelection) : List UInt64 :=
  match sel.serialBytes with
  | none => [UInt64.ofNat sel.nameId, 0, 0]
  | some bytes =>
    [UInt64.ofNat sel.nameId, 1, UInt64.ofNat bytes.length] ++ bytes.map UInt64.ofNat

-- @describe word
def run (input : Input) : Result :=
  let childCount := (input.words[0]!).toNat
  let children := readChildren input.words childCount 1
  let selected := spScan children
  ⟨(UInt64.ofNat selected.length :: selected.flatMap encodeSelection).toArray⟩

end ParserProofs.Runtime.SerializerProperties
