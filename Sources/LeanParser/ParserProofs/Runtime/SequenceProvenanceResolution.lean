/-
Record-shaped branch-merge Sequence provenance resolution for the generated
scalar binding. The input is the raw `ClassificationFacts` bit mask of one
expression slot; the output is the same mask with a contradictory
RuntimeSequenceBox / source-object pair cleared.
-/
import ParserProofs.SequenceProvenanceFacts

namespace ParserProofs.Runtime.SequenceProvenanceResolution

structure Input where
  facts : UInt32

structure Result where
  resolvedFacts : UInt32

-- @describe scalar
def run (input : Input) : Result :=
  ⟨(ParserProofs.SequenceProvenanceFacts.resolveProvenance input.facts.toNat).toUInt32⟩

end ParserProofs.Runtime.SequenceProvenanceResolution
