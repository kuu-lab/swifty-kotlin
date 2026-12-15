import ParserProofs.JVMTypeCheckSelectionAndValidation

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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

-- @describe scalar ParserProofs.Runtime.JVMCastSelection.run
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
end

section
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

-- @describe scalar ParserProofs.Runtime.JVMInstanceCheckSelection.run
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
end

section
namespace ParserProofs.Runtime.JVMVarargElementSelection

open ParserProofs.JVMVarargElement

structure Input where
  hasBinding : UInt8
  hasSignature : UInt8
  varargIndexInBounds : UInt8
  isVararg : UInt8
  parameterTypeInBounds : UInt8
  substitutionState : UInt8

structure Result where
  action : UInt8

private def decodeSubstitution : UInt8 → SubstitutionState
  | 0 => .unchanged
  | 1 => .changed
  | _ => .unknown

private def actionCode : ElementAction → UInt8
  | .erased => 0
  | .specialized => 1
  | .needsSubstitution => 2

-- @describe scalar ParserProofs.Runtime.JVMVarargElementSelection.run
def run (input : Input) : Result :=
  let facts : SelectionFacts := {
    hasBinding := input.hasBinding != 0
    hasSignature := input.hasSignature != 0
    varargIndexInBounds := input.varargIndexInBounds != 0
    isVararg := input.isVararg != 0
    parameterTypeInBounds := input.parameterTypeInBounds != 0
  }
  ⟨actionCode (selectAction facts (decodeSubstitution input.substitutionState))⟩

end ParserProofs.Runtime.JVMVarargElementSelection
end

section
namespace ParserProofs.Runtime.JVMVarargSpreadPlan

open ParserProofs.JVMVarargElement

structure Input where
  spread : UInt8
  componentIsReference : UInt8

structure Result where
  copyArray : UInt8

-- @describe scalar ParserProofs.Runtime.JVMVarargSpreadPlan.run
def run (input : Input) : Result :=
  let representation : ArrayRepresentation :=
    if input.componentIsReference != 0 then .reference else .primitive
  ⟨if spreadNeedsCopy (input.spread != 0) representation then 1 else 0⟩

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
