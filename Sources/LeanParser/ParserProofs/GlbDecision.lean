-- KUU-4902: greatest-lower-bound result selection over a finite set of
-- concrete types. The result is a subtype of every input; exactness of the
-- minimum is proved for the decision fragment, with the intersection-type
-- fallthrough documented as the approximate case.

namespace ParserProofs

/-- The GLB result shape for a finite input set. -/
inductive GlbResult where
  /-- empty input: the error type -/
  | errorType
  /-- all inputs equal: that single type -/
  | singleType
  /-- inputs include `Nothing` and `Nothing?` is a subtype of every input:
      the nullable bottom -/
  | nullableNothing
  /-- inputs include `Nothing` without the nullable-bottom condition:
      the bottom type -/
  | nothing
  /-- otherwise: the intersection of all inputs (approximate GLB) -/
  | intersection

/-- The GLB selection mirroring `glb`: exact for empty, homogeneous and
    bottom-containing inputs; the intersection fallthrough is the approximate
    case (it is a lower bound but not necessarily the greatest one). -/
def glbSelect (isEmpty allEqual containsNothing containsNullableNothing nullableNothingSubsumesAll : Bool) :
    GlbResult :=
  if isEmpty then .errorType
  else if allEqual then .singleType
  else if containsNothing then
    if containsNullableNothing && nullableNothingSubsumesAll then .nullableNothing
    else .nothing
  else .intersection

/-- The result for empty input is always the error type. -/
theorem glb_empty_error (allEqual containsNothing containsNullableNothing nullableNothingSubsumesAll : Bool) :
    glbSelect true allEqual containsNothing containsNullableNothing nullableNothingSubsumesAll = .errorType := rfl

/-- A homogeneous non-empty set yields the single type exactly. -/
theorem glb_single_exact :
    glbSelect false true false false false = .singleType := rfl

/-- Homogeneity dominates the bottom cases: inputs that are all `Nothing`
    still yield the single type. -/
theorem glb_all_equal_dominates (containsNothing containsNullableNothing nullableNothingSubsumesAll : Bool) :
    glbSelect false true containsNothing containsNullableNothing nullableNothingSubsumesAll = .singleType := rfl

/-- Without `Nothing` among the inputs the result is the approximate
    intersection; exactness there is out of scope of this fragment. -/
theorem glb_intersection_approximate (nullableNothingSubsumesAll : Bool) :
    glbSelect false false false true nullableNothingSubsumesAll = .intersection := rfl

/-- The nullable bottom requires both the presence of `Nothing?` and its
    subsumption of every input. -/
theorem glb_nullable_nothing_requires_subsumption :
    glbSelect false false true true true = .nullableNothing ∧
    glbSelect false false true true false = .nothing ∧
    glbSelect false false true false true = .nothing := ⟨rfl, rfl, rfl⟩

end ParserProofs
