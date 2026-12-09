/-
Record-shaped inline recursive-callee detection for the generated scan
binding. Input is the adjacency encoding `[nodeCount, degree, targets...]...`;
the recursive positions are emitted in the trailing array. Malformed input
reports valid = 0.
-/
import ParserProofs.InlineRecursiveCallees

namespace ParserProofs.Runtime.InlineRecursiveCallees

open ParserProofs.InlineRecursiveCallees

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  positions : Array UInt64

private def decode (vals : Array UInt64) : Option IRCGraph :=
  let inputCount := vals.size
  let wordAt := fun index => (vals.getD index 0).toNat
  if inputCount < 1 then none
  else
    let nodeCount := wordAt 0
    if nodeCount == 0 then
      if inputCount == 1 then some #[] else none
    else if nodeCount >= inputCount then none
    else
      let rec go (cursor : Nat) (remaining : Nat) (acc : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
        match remaining with
        | 0 => some (acc, cursor)
        | n + 1 =>
          if cursor >= inputCount then none
          else
            let degree := wordAt cursor
            let cursor' := cursor + 1
            if degree > inputCount - cursor' then none
            else
              let targets := (List.range degree).map fun offset => wordAt (cursor' + offset)
              if targets.any (· >= nodeCount) then none
              else go (cursor' + degree) n (acc.push targets)
      termination_by remaining
      match go 1 nodeCount #[] with
      | none => none
      | some (graph, cursor) =>
        if cursor == inputCount then some graph else none

-- @describe word
def run (input : Input) : Result :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some graph =>
    ⟨1, ((ircRecursiveCallees graph).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.InlineRecursiveCallees
