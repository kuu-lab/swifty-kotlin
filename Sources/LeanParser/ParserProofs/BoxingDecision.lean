-- KUU-4859: the boxing/unboxing necessity decision. Whether a value must be
-- unboxed (or boxed for copy) at the ABI boundary is decided from the source
-- and target type classifications; the proofs pin the existing exceptions —
-- nullable primitives, Any, the String aggregate, and the double/float
-- sentinel exclusion — over the finite case space.

namespace ParserProofs

/-- Primitive type ids, mirroring the compiler's PrimitiveType ordering.
    15 encodes "not a primitive". -/
def primBoolean : Nat := 0
def primChar : Nat := 1
def primInt : Nat := 2
def primLong : Nat := 3
def primFloat : Nat := 4
def primDouble : Nat := 5

/-- Source type categories. -/
def catAnyOrNullableAny : Nat := 0
def catNonValueClassReference : Nat := 1
def catTypeParam : Nat := 2
def catPrimitiveNullable : Nat := 3
def catPrimitiveNonNull : Nat := 4
def catOther : Nat := 5

/-- The decision input: source classification plus the target shape. -/
structure BoxInput where
  sourceCategory : Nat
  sourcePrimitive : Nat
  targetIsPrimitiveNonNull : Bool
  targetPrimitive : Nat
  targetIsPrimitiveNullable : Bool
  targetIsNonNullStringStruct : Bool
  deriving DecidableEq

/-- Unboxing decision, mirroring the production rules:
    - Any / nullable Any unboxes to non-null primitives and the String aggregate
    - non-value-class references and type parameters unbox to non-null primitives
    - nullable primitives unbox to the same non-null primitive
    - non-null primitives unbox to the same non-null primitive EXCEPT double
      and float, whose bit patterns collide with the null sentinel -/
def needsUnboxing (input : BoxInput) : Bool :=
  if input.sourceCategory == catAnyOrNullableAny then
    input.targetIsPrimitiveNonNull || input.targetIsNonNullStringStruct
  else if input.sourceCategory == catNonValueClassReference then
    input.targetIsPrimitiveNonNull
  else if input.sourceCategory == catTypeParam then
    input.targetIsPrimitiveNonNull
  else if input.sourceCategory == catPrimitiveNullable then
    input.targetIsPrimitiveNonNull && input.targetPrimitive == input.sourcePrimitive
  else if input.sourceCategory == catPrimitiveNonNull then
    input.targetIsPrimitiveNonNull && input.targetPrimitive == input.sourcePrimitive
      && input.sourcePrimitive != primFloat && input.sourcePrimitive != primDouble
  else
    false

/-- Boxing-for-copy decision: a non-null primitive copied into the same
    nullable primitive boxes. -/
def needsBoxingForCopy (input : BoxInput) : Bool :=
  input.sourceCategory == catPrimitiveNonNull
    && input.targetIsPrimitiveNullable
    && input.targetPrimitive == input.sourcePrimitive

def mkInput (cat sp : Nat) (tnp tp : Nat) (tnpl ss : Bool) : BoxInput :=
  ⟨cat, sp, tnp == 1, tp, tnpl, ss⟩

/- The finite exception cases. -/

/-- Double does not unbox non-null to non-null: the null-sentinel collision. -/
theorem double_nonnull_never_unboxes :
    needsUnboxing (mkInput catPrimitiveNonNull primDouble 1 primDouble false false) = false := rfl

/-- Float does not unbox non-null to non-null either. -/
theorem float_nonnull_never_unboxes :
    needsUnboxing (mkInput catPrimitiveNonNull primFloat 1 primFloat false false) = false := rfl

/-- Boolean, char, int and long DO unbox non-null to non-null — the sentinel
    cannot collide with a valid value for these. -/
theorem safe_primitives_unbox :
    needsUnboxing (mkInput catPrimitiveNonNull primBoolean 1 primBoolean false false) = true
    ∧ needsUnboxing (mkInput catPrimitiveNonNull primChar 1 primChar false false) = true
    ∧ needsUnboxing (mkInput catPrimitiveNonNull primInt 1 primInt false false) = true
    ∧ needsUnboxing (mkInput catPrimitiveNonNull primLong 1 primLong false false) = true := by
  simp [needsUnboxing, mkInput, catPrimitiveNonNull, primBoolean, primChar, primInt, primLong, primFloat, primDouble]

/-- The exception is exactly double/float: every other small primitive id
    unboxes. Proved over the finite list of the remaining primitives in one
    decision. -/
theorem only_float_double_excepted :
    (List.range 6).all fun p =>
      (p == primFloat || p == primDouble)
        || needsUnboxing (mkInput catPrimitiveNonNull p 1 p false false) := by
  native_decide

/-- Nullable primitive unboxes to the same non-null primitive. -/
theorem nullable_primitive_unboxes (p : Nat) :
    needsUnboxing (mkInput catPrimitiveNullable p 1 p false false) = true := by
  simp [needsUnboxing, mkInput, catPrimitiveNullable, catAnyOrNullableAny, catNonValueClassReference, catTypeParam]

/-- Any unboxes to the String aggregate even when the target is not a
    primitive — the existing string exception. -/
theorem any_unboxes_to_string_aggregate :
    needsUnboxing (mkInput catAnyOrNullableAny 15 0 15 false true) = true := rfl

/-- Any does not unbox to a reference target. -/
theorem any_never_unboxes_to_reference :
    needsUnboxing (mkInput catAnyOrNullableAny 15 0 15 false false) = false := rfl

/-- Any unboxes to non-null primitives. -/
theorem any_unboxes_to_primitive :
    needsUnboxing (mkInput catAnyOrNullableAny 15 1 primInt false false) = true := rfl

/-- Non-value-class references unbox only to non-null primitives. -/
theorem reference_unbox_shape :
    needsUnboxing (mkInput catNonValueClassReference 15 1 primLong false false) = true
    ∧ needsUnboxing (mkInput catNonValueClassReference 15 0 15 false true) = false := by
  simp [needsUnboxing, mkInput, catNonValueClassReference, catAnyOrNullableAny]

/-- Mismatched primitives never unbox: a nullable int does not unbox to long. -/
theorem mismatched_primitives_never_unbox :
    needsUnboxing (mkInput catPrimitiveNullable primInt 1 primLong false false) = false := rfl

/-- Boxing for copy fires exactly for non-null primitive into same nullable. -/
theorem boxing_for_copy_cases :
    needsBoxingForCopy (mkInput catPrimitiveNonNull primInt 0 primInt true false) = true
    ∧ needsBoxingForCopy (mkInput catPrimitiveNullable primInt 0 primInt true false) = false
    ∧ needsBoxingForCopy (mkInput catPrimitiveNonNull primInt 0 primLong true false) = false := by
  simp [needsBoxingForCopy, mkInput, catPrimitiveNonNull, catPrimitiveNullable, primInt, primLong]

/-- Other categories never unbox. -/
theorem other_category_never_unboxes (tp : Nat) (ss : Bool) :
    needsUnboxing (mkInput catOther 15 1 tp false ss) = false := rfl

end ParserProofs
