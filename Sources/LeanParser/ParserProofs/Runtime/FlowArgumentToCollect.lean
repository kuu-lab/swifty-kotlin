import ParserProofs.Runtime.CoroutineGCRuntime
import ParserProofs.Flow

set_option warningAsError true

-- Sections preserve the source modules' local opens.

section
/-
Record-shaped Flow argument closure scan for the generated word binding.
Input is the flat encoding: node count, seed count, seed ids, then per node a
producer-input count and ids, followed by per-node container-write counts and
ids. Both edge families point backwards from a value to the values that may
have produced it. Invalid encodings yield valid = 0.
-/

namespace ParserProofs.Runtime.FlowArgumentClosureScan
open CoroutineReachabilityScan (inputAt decodeRows natSlice)


structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  nodes : Array UInt64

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
  hasSession : Bool
  hasReceiver : Bool
  currentThis : Option UInt32
  outerThis : Option UInt32

structure ReceiverResult where
  lookupEmit : Bool

-- @describe scalar ParserProofs.Runtime.FlowBuilderReceiver.run
def run (input : ReceiverInput) : ReceiverResult :=
  ⟨ParserProofs.FlowBuilderInference.shouldLookupEmit
    input.hasSession input.hasReceiver input.currentThis input.outerThis⟩

end ParserProofs.Runtime.FlowBuilderReceiver
end

section
namespace ParserProofs.Runtime.FlowCollectRouting

-- @describe word ParserProofs.Runtime.FlowCollectRouting.run
def run (input : ParserProofs.FlowCollectRouting.Input) : ParserProofs.FlowCollectRouting.Plan :=
  ParserProofs.FlowCollectRouting.route input

end ParserProofs.Runtime.FlowCollectRouting
end
