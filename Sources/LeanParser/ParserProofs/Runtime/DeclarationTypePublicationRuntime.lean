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

structure Result where
  probe : Probe

-- @describe scalar ParserProofs.Runtime.InferredPropertyPrecheck.run
def run (input : Shape) : Result :=
  ⟨select input⟩

end ParserProofs.Runtime.InferredPropertyPrecheck
end

section
namespace ParserProofs.Runtime.InferredPropertyPublication

open ParserProofs.InferredPropertyPublication

structure Result where
  publication : Publication

-- @describe scalar ParserProofs.Runtime.InferredPropertyPublication.run
def run (input : Shape) : Result :=
  ⟨select input⟩

end ParserProofs.Runtime.InferredPropertyPublication
end

end
