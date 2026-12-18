/-
Record-shaped Flow argument closure scan for the generated word binding.
Input is the flat encoding: node count, seed count, seed ids, then per node a
producer-input count and ids, followed by per-node container-write counts and
ids. Both edge families point backwards from a value to the values that may
have produced it. Invalid encodings yield valid = 0.
-/
import ParserProofs.FlowArgumentToCollect

namespace ParserProofs.Runtime.FlowArgumentClosureScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  nodes : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

private def natSlice (values : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun index => (inputAt values (start + index)).toNat

private def decodeRows (values : Array UInt64) (nodeCount cursor : Nat)
    (rows : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
  if _h : rows.size >= nodeCount then some (rows, cursor) else
  if cursor >= values.size then none else
  let count := (inputAt values cursor).toNat
  let cursor := cursor + 1
  if count > values.size - cursor then none else
  let rec go (remaining : Nat) (cur : Nat) (row : List Nat) : Option (List Nat × Nat) :=
    match remaining with
    | 0 => some (row, cur)
    | n + 1 =>
      let target := (inputAt values cur).toNat
      if target >= nodeCount then none
      else go n (cur + 1) (target :: row)
  do
    let (row, cursor') ← go count cursor []
    decodeRows values nodeCount cursor' (rows.push row.reverse)
termination_by nodeCount - rows.size
decreasing_by simp; omega

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, #[]⟩ else
  let nodeCount := (inputAt values 0).toNat
  let seedCount := (inputAt values 1).toNat
  if seedCount > values.size - 2 then ⟨0, #[]⟩ else
  let seeds := natSlice values 2 seedCount
  if seeds.any fun seed => seed >= nodeCount then ⟨0, #[]⟩ else
  match decodeRows values nodeCount (2 + seedCount) #[] with
  | none => ⟨0, #[]⟩
  | some (producerInputs, producerCursor) =>
    match decodeRows values nodeCount producerCursor #[] with
    | none => ⟨0, #[]⟩
    | some (containerWrites, cursor) =>
      if cursor != values.size then ⟨0, #[]⟩ else
      let nodes := ParserProofs.FlowArgumentClosure.reachableNodes {
        nodeCount := nodeCount
        seeds := seeds
        producerInputs := producerInputs
        containerWrites := containerWrites
      }
      ⟨1, (nodes.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.FlowArgumentClosureScan
