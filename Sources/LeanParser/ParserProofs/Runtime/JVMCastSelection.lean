import ParserProofs.JVMTypeCheckSelection

namespace ParserProofs.Runtime.JVMCastSelection

open ParserProofs.JVMTypeCheckSelection

structure DecisionInput where
  safe : UInt8
  hasSemanticTarget : UInt8
  runtimeTokenAvailable : UInt8
  inlineReifiedAvailable : UInt8
  mutableCollection : UInt8
  targetNullable : UInt8
  objectNullable : UInt8
  referenceTargetSupported : UInt8

structure DecisionResult where
  route : UInt8
  inlineOperation : UInt8

private def bool (value : UInt8) : Bool := value != 0

private def decodeMutableCollection : UInt8 → Option MutableCollectionKind
  | 1 => some .mutableIterable
  | 2 => some .mutableIterator
  | 3 => some .mutableCollection
  | 4 => some .mutableList
  | 5 => some .mutableSet
  | 6 => some .mutableMap
  | _ => none

private def encodeCastRoute : CastRoute → UInt8
  | .runtimeToken => 0
  | .inlineReified => 1
  | .mutableUnsafeNullable => 2
  | .mutableUnsafeNonNull => 3
  | .mutableSafe => 4
  | .referenceUnsafeNullError => 5
  | .referenceUnsafeConvert => 6
  | .referenceSafeInstanceOf => 7
  | .unsupportedSafeCast => 8

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let facts : CastFacts := {
    safe := bool input.safe
    hasSemanticTarget := bool input.hasSemanticTarget
    runtimeTokenAvailable := bool input.runtimeTokenAvailable
    inlineReifiedAvailable := bool input.inlineReifiedAvailable
    mutableCollection := decodeMutableCollection input.mutableCollection
    targetNullable := bool input.targetNullable
    objectNullable := bool input.objectNullable
    referenceTargetSupported := bool input.referenceTargetSupported
  }
  ⟨encodeCastRoute (decideCast facts), castInlineOperation facts⟩

end ParserProofs.Runtime.JVMCastSelection
