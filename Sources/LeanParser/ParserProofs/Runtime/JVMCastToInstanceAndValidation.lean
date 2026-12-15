import ParserProofs.JVMTypeCheckSelectionAndValidation

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe scalar ParserProofs.Runtime.JVMCastSelection.run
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
end

section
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

-- @describe scalar ParserProofs.Runtime.JVMInstanceCheckSelection.run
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
end

section
namespace ParserProofs.Runtime.JVMVarargElementSelection

open ParserProofs.JVMVarargElement

structure Input where
  hasBinding : Bool
  hasSignature : Bool
  varargIndexInBounds : Bool
  isVararg : Bool
  parameterTypeInBounds : Bool
  substitutionState : SubstitutionState

structure Result where
  action : ElementAction

-- @describe scalar ParserProofs.Runtime.JVMVarargElementSelection.run
def run (input : Input) : Result :=
  let facts : SelectionFacts := {
    hasBinding := input.hasBinding
    hasSignature := input.hasSignature
    varargIndexInBounds := input.varargIndexInBounds
    isVararg := input.isVararg
    parameterTypeInBounds := input.parameterTypeInBounds
  }
  ⟨selectAction facts input.substitutionState⟩

end ParserProofs.Runtime.JVMVarargElementSelection
end

section
namespace ParserProofs.Runtime.JVMVarargSpreadPlan

open ParserProofs.JVMVarargElement

structure Input where
  spread : Bool
  componentIsReference : Bool

structure Result where
  copyArray : Bool

-- @describe scalar ParserProofs.Runtime.JVMVarargSpreadPlan.run
def run (input : Input) : Result :=
  let representation : ArrayRepresentation :=
    if input.componentIsReference then .reference else .primitive
  ⟨spreadNeedsCopy input.spread representation⟩

end ParserProofs.Runtime.JVMVarargSpreadPlan
end

section
/-
Byte-array @JvmRecord validation planning for the generated word binding.
-/

namespace ParserProofs.Runtime.JvmRecordValidation

structure ScanInput where
  bytes : ByteArray
  paramCount : UInt64
  superCount : UInt64
  propertyCount : UInt64

structure ScanResult where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.JvmRecordValidation.run
def run (input : ScanInput) : ScanResult :=
  let plan := ParserProofs.JvmRecordValidation.diagnostics
    input.bytes.toList input.paramCount.toNat input.superCount.toNat input.propertyCount.toNat
  let diagnosticCount := plan.length / 2
  ⟨((UInt64.ofNat diagnosticCount) :: plan.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.JvmRecordValidation
end
