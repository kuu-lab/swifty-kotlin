/-
Record-shaped innermost expression search for the generated scan binding.
Entries are flat (start, end, id) triplets; status 1 + exprID on hit, status 0 otherwise.
-/
import ParserProofs.InnermostExpr

namespace ParserProofs.Runtime.InnermostExpr

open ParserProofs

structure Input where
  entries : Array UInt64
  offset : UInt64

structure Result where
  status : UInt64
  exprID : UInt64

-- @describe word
def run (input : Input) : Result :=
  let flat := input.entries.toList.map UInt64.toNat
  let rec buildEntries (rest : List Nat) (acc : Array IEEntry) : Array IEEntry :=
    match rest with
    | s :: e :: i :: tail => buildEntries tail (acc.push ⟨s, e, i⟩)
    | _ => acc
  let entries := buildEntries flat #[]
  match ieScan entries input.offset.toNat with
  | none => ⟨0, 0⟩
  | some id => ⟨1, UInt64.ofNat id⟩

end ParserProofs.Runtime.InnermostExpr
