import ParserProofs.JVMTypeCheckSelection

namespace ParserProofs.Runtime.JVMInstanceCheckSelection

open ParserProofs.JVMTypeCheckSelection

structure DecisionInput where
  runtimeTokenAvailable : UInt8
  inlineReifiedAvailable : UInt8
  mutableCollection : UInt8
  referenceFactsKnown : UInt8
  referenceTargetSupported : UInt8
  nullableTarget : UInt8

structure DecisionResult where
  route : UInt8
  nullIsInstance : UInt8

private def bool (value : UInt8) : Bool := value != 0

private def decodeMutableCollection : UInt8 → Option MutableCollectionKind
  | 1 => some .mutableIterable
  | 2 => some .mutableIterator
  | 3 => some .mutableCollection
  | 4 => some .mutableList
  | 5 => some .mutableSet
  | 6 => some .mutableMap
  | _ => none

private def encodeInstanceCheckRoute : InstanceCheckRoute → UInt8
  | .runtimeToken => 0
  | .inlineReified => 1
  | .needReferenceFacts => 2
  | .mutableCollectionCheck => 3
  | .referenceInstanceOf => 4
  | .unsupported => 5

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let facts : InstanceCheckFacts := {
    runtimeTokenAvailable := bool input.runtimeTokenAvailable
    inlineReifiedAvailable := bool input.inlineReifiedAvailable
    mutableCollection := decodeMutableCollection input.mutableCollection
    referenceFactsKnown := bool input.referenceFactsKnown
    referenceTargetSupported := bool input.referenceTargetSupported
    nullableTarget := bool input.nullableTarget
  }
  ⟨encodeInstanceCheckRoute (decideInstanceCheck facts), if instanceNullIsInstance facts then 1 else 0⟩

end ParserProofs.Runtime.JVMInstanceCheckSelection
