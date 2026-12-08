/-
Record-shaped coroutine reachability scan for the generated word binding.
Input is the flat graph encoding: block count, then per row a length and the
successor ids. Invalid encodings yield valid = 0.
-/
import ParserProofs.CoroutineReachability

namespace ParserProofs.Runtime.CoroutineReachabilityScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  order : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private partial def decodeRows (values : Array UInt64) (blockCount cursor : Nat) (graph : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
  if graph.size >= blockCount then some (graph, cursor) else
  if cursor >= values.size then none else
  let count := (inputAt values cursor).toNat
  let cursor := cursor + 1
  if count > values.size - cursor then none else
  let rec go (remaining : Nat) (cur : Nat) (row : List Nat) : Option (List Nat × Nat) :=
    match remaining with
    | 0 => some (row, cur)
    | n + 1 =>
      let target := (inputAt values cur).toNat
      if target >= blockCount then none
      else go n (cur + 1) (target :: row)
  match go count cursor [] with
  | none => none
  | some (row, cursor') => decodeRows values blockCount cursor' (graph.push row.reverse)

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size == 0 then ⟨0, #[]⟩ else
  let blockCount := (inputAt values 0).toNat
  if blockCount >= values.size then ⟨0, #[]⟩ else
  match decodeRows values blockCount 1 #[] with
  | none => ⟨0, #[]⟩
  | some (graph, cursor) =>
    if cursor != values.size then ⟨0, #[]⟩ else
    ⟨1, ((CoroutineReachability.blockOrder graph).map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.CoroutineReachabilityScan
