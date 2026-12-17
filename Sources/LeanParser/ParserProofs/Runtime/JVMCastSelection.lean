import ParserProofs.JVMTypeCheckSelectionAndValidation

namespace ParserProofs.Runtime.JVMCastSelection

open ParserProofs.JVMTypeCheckSelection

structure DecisionInput where
  safe : Bool
  hasSemanticTarget : Bool
  runtimeTokenAvailable : Bool
  inlineReifiedAvailable : Bool
  mutableCollection : Option MutableCollectionKind
  targetNullable : Bool
  objectNullable : Bool
  referenceTargetSupported : Bool

structure DecisionResult where
  route : CastRoute
  inlineOperation : UInt8

-- @describe scalar
def run (input : DecisionInput) : DecisionResult :=
  let facts : CastFacts := {
    safe := input.safe
    hasSemanticTarget := input.hasSemanticTarget
    runtimeTokenAvailable := input.runtimeTokenAvailable
    inlineReifiedAvailable := input.inlineReifiedAvailable
    mutableCollection := input.mutableCollection
    targetNullable := input.targetNullable
    objectNullable := input.objectNullable
    referenceTargetSupported := input.referenceTargetSupported
  }
  ⟨decideCast facts, castInlineOperation facts⟩

end ParserProofs.Runtime.JVMCastSelection
