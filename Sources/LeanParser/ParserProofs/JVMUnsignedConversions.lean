namespace ParserProofs.JVMUnsignedConversions

def needsNullCheck (typesDiffer targetNullable sourceReference targetReference
    sourceNullableUnsignedArray targetNullableUnsignedArray : Bool) : Bool :=
  typesDiffer && targetNullable && sourceReference && targetReference &&
    (sourceNullableUnsignedArray || targetNullableUnsignedArray)

inductive TemporaryUse where
  | call (typesDiffer calleeSuspend inlineContinuation : Bool)
  | arrayLoad
  | arrayStore (arrayHasUnsignedName : Bool)
  | print
  | returnValue (inlineContinuation : Bool)

inductive Temporary where
  | unchanged
  | declaredResult
  | boxedArray
  | nullableObject

def temporary (nullableUnsignedArray : Bool) (use : TemporaryUse) : Temporary :=
  if !nullableUnsignedArray then .unchanged else
    match use with
    | .call typesDiffer calleeSuspend inlineContinuation =>
      if calleeSuspend && inlineContinuation then .nullableObject
      else if typesDiffer then .declaredResult
      else .unchanged
    | .arrayLoad => .boxedArray
    | .arrayStore arrayHasUnsignedName => if arrayHasUnsignedName then .unchanged else .boxedArray
    | .print => .nullableObject
    | .returnValue inlineContinuation => if inlineContinuation then .nullableObject else .unchanged

theorem needsNullCheck_iff (typesDiffer targetNullable sourceReference targetReference
    sourceNullableUnsignedArray targetNullableUnsignedArray : Bool) :
    needsNullCheck typesDiffer targetNullable sourceReference targetReference
      sourceNullableUnsignedArray targetNullableUnsignedArray = true ↔
    typesDiffer = true ∧ targetNullable = true ∧ sourceReference = true ∧ targetReference = true ∧
      (sourceNullableUnsignedArray = true ∨ targetNullableUnsignedArray = true) := by
  simp [needsNullCheck, Bool.and_eq_true, Bool.or_eq_true, and_assoc]

theorem otherValuesUnchanged (use : TemporaryUse) : temporary false use = .unchanged := rfl

theorem inlineSuspendResultIsObject (typesDiffer : Bool) :
    temporary true (.call typesDiffer true true) = .nullableObject := rfl

theorem ordinaryCallUsesDeclaredResultExactlyWhenTypesDiffer
    (typesDiffer calleeSuspend inlineContinuation : Bool)
    (ordinary : (calleeSuspend && inlineContinuation) = false) :
    temporary true (.call typesDiffer calleeSuspend inlineContinuation) =
      (if typesDiffer then .declaredResult else .unchanged) := by
  simp [temporary, ordinary]

theorem unsignedArrayStoresKeepTheirValue :
    temporary true (.arrayStore true) = .unchanged := rfl

end ParserProofs.JVMUnsignedConversions
