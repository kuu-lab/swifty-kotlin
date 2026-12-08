/-
Record-shaped declaration reference-edge scan for the generated binding.
Input is `[declCount, (id, name, identCount, idents...)..., convCount, convs...]`;
the trailing array reproduces the original flat `(len, targets...)` encoding.
Malformed input reports valid = 0.
-/
import ParserProofs.DeclarationReferenceEdges

namespace ParserProofs.Runtime.DeclarationReferenceEdges

open ParserProofs.DeclarationReferenceEdges

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def decode (vals : Array UInt64) : Option (List DGDecl × List Nat) :=
  let total := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  if total < 1 then none
  else
    let declarationCount := wordAt 0
    let rec go (cursor : Nat) (remaining : Nat) (acc : List DGDecl) : Option (List DGDecl × Nat) :=
      match remaining with
      | 0 => some (acc.reverse, cursor)
      | n + 1 =>
        if cursor + 2 >= total then none
        else
          let id := wordAt cursor
          let name := wordAt (cursor + 1)
          let identCount := wordAt (cursor + 2)
          if cursor + 3 > total || identCount > total - (cursor + 3) then none
          else
            let identifiers := (List.range identCount).map fun offset => wordAt (cursor + 3 + offset)
            go (cursor + 3 + identCount) n ({ id := id, name := name, identifiers := identifiers } :: acc)
    termination_by remaining
    match go 1 declarationCount [] with
    | none => none
    | some (declarations, index) =>
      if index >= total then none
      else
        let conventionCount := wordAt index
        if conventionCount > total - (index + 1) then none
        else
          let conventions := (List.range conventionCount).map fun offset => wordAt (index + 1 + offset)
          if index + 1 + conventionCount == total then some (declarations, conventions) else none

-- @describe word
def run (input : Input) : Result :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some (declarations, conventions) =>
    let references := dgBuild declarations conventions
    let encoded := references.flatMap fun targetIDs =>
      UInt64.ofNat targetIDs.length :: targetIDs.map UInt64.ofNat
    ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.DeclarationReferenceEdges
