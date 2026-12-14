namespace ParserProofs.FlowBuilderInference

def shouldLookupEmit (hasSession hasReceiver : Bool) (currentThis outerThis : Option UInt32) : Bool :=
  hasReceiver && (!hasSession || currentThis != outerThis)

inductive Projection where
  | invariant (type : UInt32)
  | contravariant (type : UInt32)
  | covariant (type : UInt32)
  | star

def Projection.elementType : Projection → Option UInt32
  | .invariant type | .contravariant type | .covariant type => some type
  | .star => none

inductive ElementPlan where
  | fixed (type : UInt32)
  | joinEmissions
  | noEvidence

def selectElement (preferred : Option UInt32) (projection : Option Projection)
    (hasEmissions : Bool) : ElementPlan :=
  match preferred.orElse (fun () => projection.bind Projection.elementType) with
  | some type => .fixed type
  | none => if hasEmissions then .joinEmissions else .noEvidence

theorem no_receiver (hasSession : Bool) (currentThis outerThis : Option UInt32) :
    shouldLookupEmit hasSession false currentThis outerThis = false := rfl

theorem outer_receiver (outerThis : Option UInt32) :
    shouldLookupEmit true true outerThis outerThis = false := by
  simp [shouldLookupEmit]

theorem inner_receiver (currentThis outerThis : Option UInt32) (distinct : currentThis ≠ outerThis) :
    shouldLookupEmit true true currentThis outerThis = true := by
  simp [shouldLookupEmit, distinct]

theorem preferred_wins (type : UInt32) (projection : Option Projection) (hasEmissions : Bool) :
    selectElement (some type) projection hasEmissions = .fixed type := rfl

theorem projected_type (projection : Projection) (type : UInt32)
    (concrete : projection.elementType = some type) (hasEmissions : Bool) :
    selectElement none (some projection) hasEmissions = .fixed type := by
  simp [selectElement, concrete, Option.orElse]

theorem star_defers_to_emissions (hasEmissions : Bool) :
    selectElement none (some .star) hasEmissions =
      (if hasEmissions then .joinEmissions else .noEvidence) := rfl

theorem no_type_evidence : selectElement none none false = .noEvidence := rfl

end ParserProofs.FlowBuilderInference
