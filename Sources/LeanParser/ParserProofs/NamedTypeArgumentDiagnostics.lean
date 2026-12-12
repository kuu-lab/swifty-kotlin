namespace ParserProofs.NamedTypeArgumentDiagnostics

structure Segment where
  argumentCount : Nat
  isEnclosingClassifier : Bool
  expectedCount : Option Nat

inductive Decision where
  | keep
  | rejectQualifier
  | arityExceeded
  deriving DecidableEq

def classify (segment : Segment) (isQualifier isQualified : Bool) : Decision :=
  if segment.argumentCount == 0 then .keep
  else if isQualifier && !segment.isEnclosingClassifier then .rejectQualifier
  else if isQualified && (segment.expectedCount.any (· < segment.argumentCount)) then
    .arityExceeded
  else .keep

def plan (segments : List Segment) : List Decision :=
  let count := segments.length
  segments.mapIdx fun index segment => classify segment (index + 1 < count) (count > 1)

theorem plan_length (segments : List Segment) : (plan segments).length = segments.length := by
  simp [plan]

theorem plan_in_source_order (segments : List Segment) (index : Nat)
    (inBounds : index < segments.length) :
    (plan segments)[index]'(by simpa [plan_length] using inBounds) =
      classify segments[index] (index + 1 < segments.length) (segments.length > 1) := by
  simp [plan]

theorem empty_arguments_keep (enclosing : Bool) (expected : Option Nat)
    (isQualifier isQualified : Bool) :
    classify ⟨0, enclosing, expected⟩ isQualifier isQualified = .keep := by
  simp [classify]

theorem qualifier_rejection_precedes_arity (actual : Nat) (positive : actual ≠ 0)
    (expected : Option Nat) (isQualified : Bool) :
    classify ⟨actual, false, expected⟩ true isQualified = .rejectQualifier := by
  simp [classify, positive]

theorem arity_requires_resolved_segment (actual : Nat) (enclosing isQualifier isQualified : Bool) :
    classify ⟨actual, enclosing, none⟩ isQualifier isQualified ≠ .arityExceeded := by
  simp only [classify, Option.any, Bool.and_false, Bool.false_eq_true, ↓reduceIte]
  split <;> simp
  split <;> simp

theorem single_segment_keeps_arguments (segment : Segment) : plan [segment] = [.keep] := by
  simp [plan, List.mapIdx, List.mapIdx.go, classify]

theorem resolved_arity_exceeded_iff (actual expected : Nat) (positive : actual ≠ 0)
    (isQualifier : Bool) :
    classify ⟨actual, true, some expected⟩ isQualifier true = .arityExceeded ↔ expected < actual := by
  simp [classify, positive]

end ParserProofs.NamedTypeArgumentDiagnostics
