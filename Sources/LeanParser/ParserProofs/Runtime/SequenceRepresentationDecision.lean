/-
Record-shaped Sequence runtime-representation decision for the generated
scalar binding. The input is the raw `ClassificationFacts` bit mask of one
expression slot; the output is the representation tag (runtimeBox 0,
sourceObject 1, notSequence 2, unknown 3).
-/
import ParserProofs.SequenceProvenanceFacts

namespace ParserProofs.Runtime.SequenceRepresentationDecision

structure Input where
  facts : UInt32

structure Result where
  representation : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨ParserProofs.SequenceProvenanceFacts.representationTag input.facts.toNat⟩

end ParserProofs.Runtime.SequenceRepresentationDecision
