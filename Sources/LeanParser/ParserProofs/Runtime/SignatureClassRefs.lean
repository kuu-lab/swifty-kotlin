/-
Record-shaped signature class-reference scan for the generated binding.
Input is `[byteCount, signature bytes...]`; the trailing array reproduces the
original flattened name encoding. Malformed input reports valid = 0.
-/
import ParserProofs.SignatureClassRefs

namespace ParserProofs.Runtime.SignatureClassRefs

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def flattenRefs (refs : List (List UInt8)) : List UInt64 :=
  UInt64.ofNat refs.length :: refs.flatMap fun name =>
    UInt64.ofNat name.length :: name.map fun b => UInt64.ofNat b.toNat

-- @describe word
def run (input : Input) : Result :=
  let values := input.words.toList
  match values with
  | [] => ⟨0, #[]⟩
  | countCell :: rest =>
    let byteCount := countCell.toNat
    if rest.length != byteCount then ⟨0, #[]⟩
    else
      let bytes := rest.map fun cell => (cell.toNat % 256).toUInt8
      ⟨1, (flattenRefs (ParserProofs.scanAll bytes)).toArray⟩

end ParserProofs.Runtime.SignatureClassRefs
