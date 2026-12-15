import ParserProofs.FlowArgumentToCollect

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
/-
Record-shaped Flow argument closure scan for the generated word binding.
Input is the flat encoding: node count, seed count, seed ids, then per node a
producer-input count and ids, followed by per-node container-write counts and
ids. Both edge families point backwards from a value to the values that may
have produced it. Invalid encodings yield valid = 0.
-/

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

private partial def decodeRows (values : Array UInt64) (nodeCount cursor : Nat)
    (rows : Array (List Nat)) : Option (Array (List Nat) × Nat) :=
  if rows.size >= nodeCount then some (rows, cursor) else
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

-- @describe word ParserProofs.Runtime.FlowArgumentClosureScan.run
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
end

section
namespace ParserProofs.Runtime.FlowBuilderElement
open ParserProofs.FlowBuilderInference

structure ElementInput where
  hasPreferred : UInt8
  preferredType : UInt32
  projectionKind : UInt8
  projectedType : UInt32
  hasEmissions : UInt8

structure ElementResult where
  tag : UInt8
  type : UInt32

private def decodeProjection (kind : UInt8) (type : UInt32) : Option Projection :=
  match kind with
  | 1 => some (.invariant type)
  | 2 => some (.contravariant type)
  | 3 => some (.covariant type)
  | 4 => some .star
  | _ => none

-- @describe scalar ParserProofs.Runtime.FlowBuilderElement.run
def run (input : ElementInput) : ElementResult :=
  let preferred := if input.hasPreferred != 0 then some input.preferredType else none
  match selectElement preferred (decodeProjection input.projectionKind input.projectedType)
      (input.hasEmissions != 0) with
  | .noEvidence => ⟨0, 0⟩
  | .fixed type => ⟨1, type⟩
  | .joinEmissions => ⟨2, 0⟩

end ParserProofs.Runtime.FlowBuilderElement
end

section
namespace ParserProofs.Runtime.FlowBuilderReceiver

structure ReceiverInput where
  hasSession : UInt8
  hasReceiver : UInt8
  currentThis : UInt64
  outerThis : UInt64

structure ReceiverResult where
  lookupEmit : UInt8

private def decodeSymbol (word : UInt64) : Option UInt32 :=
  if word == 0 then none else some (word - 1).toUInt32

-- @describe scalar ParserProofs.Runtime.FlowBuilderReceiver.run
def run (input : ReceiverInput) : ReceiverResult :=
  ⟨if ParserProofs.FlowBuilderInference.shouldLookupEmit
      (input.hasSession != 0) (input.hasReceiver != 0)
      (decodeSymbol input.currentThis) (decodeSymbol input.outerThis)
    then 1 else 0⟩

end ParserProofs.Runtime.FlowBuilderReceiver
end

section
namespace ParserProofs.Runtime.FlowCollectRouting

structure Input where
  operation : UInt64
  argumentCount : UInt64
  hasFlowHandle : Bool
  hasRealDeclaration : Bool

structure Verdict where
  target : UInt64
  argumentLayout : UInt64

-- @describe word ParserProofs.Runtime.FlowCollectRouting.run
def run (input : Input) : Verdict :=
  let plan := ParserProofs.FlowCollectRouting.route
    ⟨input.operation, input.argumentCount, input.hasFlowHandle, input.hasRealDeclaration⟩
  ⟨plan.target, plan.argumentLayout⟩

end ParserProofs.Runtime.FlowCollectRouting
end
