import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Runtime.JVMInstanceCheckSelection

open ParserProofs.JVMTypeCheckSelection

structure DecisionInput where
  runtimeTokenAvailable : Bool
  inlineReifiedAvailable : Bool
  mutableCollection : Option MutableCollectionKind
  referenceFactsKnown : Bool
  referenceTargetSupported : Bool
  nullableTarget : Bool

structure DecisionResult where
  route : InstanceCheckRoute
  nullIsInstance : Bool

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let facts : InstanceCheckFacts := {
    runtimeTokenAvailable := input.runtimeTokenAvailable
    inlineReifiedAvailable := input.inlineReifiedAvailable
    mutableCollection := input.mutableCollection
    referenceFactsKnown := input.referenceFactsKnown
    referenceTargetSupported := input.referenceTargetSupported
    nullableTarget := input.nullableTarget
  }
  ⟨decideInstanceCheck facts, instanceNullIsInstance facts⟩

end ParserProofs.Runtime.JVMInstanceCheckSelection
