import SemaProofs.DeclarationTypePublicationPlans

set_option warningAsError true

section

/- Original module: AnonymousExposure. -/

namespace ParserProofs.Runtime.AnonymousExposure

open ParserProofs.AnonymousExposure

inductive Action where
  | keepPrivate
  | descend
  | keepNominal
  | exposeSupertype
  | exposeAny
  | rejectMultipleSupertypes
  deriving DecidableEq

structure ScanInput where
  supertypes : Array UInt64
  ownerIsPrivate : Bool
  isRoot : Bool
  nodeIsClass : Bool
  symbolIsClass : Bool
  symbolIsSynthetic : Bool
  symbolIsObjectLiteralSynthetic : Bool
  nullability : Nullability

structure ScanResult where
  action : Action
  selectedIndex : Option Nat
  nullability : Nullability

-- @describe word ParserProofs.Runtime.AnonymousExposure.run
def run (input : ScanInput) : ScanResult :=
  let query : Query := {
    ownerIsPrivate := input.ownerIsPrivate
    isRoot := input.isRoot
    nodeIsClass := input.nodeIsClass
    symbolIsClass := input.symbolIsClass
    symbolIsSynthetic := input.symbolIsSynthetic
    symbolIsObjectLiteralSynthetic := input.symbolIsObjectLiteralSynthetic
    supertypes := input.supertypes.toList.map fun word => ⟨(word != 0)⟩
    nullability := input.nullability
  }
  let nullability := replacementNullability query
  match decide query with
  | .keepPrivate => ⟨.keepPrivate, none, nullability⟩
  | .descend => ⟨.descend, none, nullability⟩
  | .keepNominal => ⟨.keepNominal, none, nullability⟩
  | .exposeSupertype index => ⟨.exposeSupertype, some index, nullability⟩
  | .exposeAny => ⟨.exposeAny, none, nullability⟩
  | .rejectMultipleSupertypes => ⟨.rejectMultipleSupertypes, none, nullability⟩

end ParserProofs.Runtime.AnonymousExposure

end

section

/- Original module: InferredPropertyPrecheckToPublication. -/

-- Sections preserve the source modules' local opens.

section
namespace ParserProofs.Runtime.InferredPropertyPrecheck

open ParserProofs.InferredPropertyPrecheck

structure Input where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasResolvedReceiver : Bool
  isVar : Bool
  hasTypeParameters : Bool
  hasContextReceivers : Bool
  getter : GetterShape
  getterHasReturnType : Bool
  setter : SetterShape
  hasInitializer : Bool
  hasDelegate : Bool
  isLazyDelegate : Bool
  hasDelegateParameters : Bool
  hasDelegateExpressionBody : Bool

structure Result where
  probe : Probe

-- @describe scalar ParserProofs.Runtime.InferredPropertyPrecheck.run
def run (input : Input) : Result :=
  ⟨select {
    hasDeclaredType := input.hasDeclaredType
    hasBackingField := input.hasBackingField
    hasReceiver := input.hasReceiver
    hasResolvedReceiver := input.hasResolvedReceiver
    isVar := input.isVar
    hasTypeParameters := input.hasTypeParameters
    hasContextReceivers := input.hasContextReceivers
    getter := input.getter
    getterHasReturnType := input.getterHasReturnType
    setter := input.setter
    hasInitializer := input.hasInitializer
    hasDelegate := input.hasDelegate
    isLazyDelegate := input.isLazyDelegate
    hasDelegateParameters := input.hasDelegateParameters
    hasDelegateExpressionBody := input.hasDelegateExpressionBody
  }⟩

end ParserProofs.Runtime.InferredPropertyPrecheck
end

section
namespace ParserProofs.Runtime.InferredPropertyPublication

open ParserProofs.InferredPropertyPublication

structure Input where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasDelegate : Bool
  hasInitializer : Bool
  isVar : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  getterHasReturnType : Bool
  getterBody : AccessorBody
  hasSetter : Bool
  setterHasBody : Bool

structure Result where
  publication : Publication

-- @describe scalar ParserProofs.Runtime.InferredPropertyPublication.run
def run (input : Input) : Result :=
  ⟨select {
    hasDeclaredType := input.hasDeclaredType
    hasBackingField := input.hasBackingField
    hasReceiver := input.hasReceiver
    hasDelegate := input.hasDelegate
    hasInitializer := input.hasInitializer
    isVar := input.isVar
    hasContextReceivers := input.hasContextReceivers
    hasTypeParameters := input.hasTypeParameters
    getterHasReturnType := input.getterHasReturnType
    getterBody := input.getterBody
    hasSetter := input.hasSetter
    setterHasBody := input.setterHasBody
  }⟩

end ParserProofs.Runtime.InferredPropertyPublication
end

end
