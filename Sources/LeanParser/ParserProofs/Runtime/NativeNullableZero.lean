namespace ParserProofs.Runtime.NativeNullableZero

inductive Shape where
  | primitive
  | nullablePrimitive
  | platformPrimitive
  | nominal
  | unit
  | nullableUnit
  | platformUnit
  | other

structure Input where
  shape : Shape
  isEnum : Bool
  isCharset : Bool

structure Result where
  preservesZero : Bool

/-- A jump-if-non-null compares only against the sentinel for raw scalar
    representations. Zero is additionally null for reference-like values. -/
-- @describe scalar
def run (input : Input) : Result :=
  ⟨match input.shape with
   | .nullablePrimitive | .platformPrimitive | .unit | .nullableUnit | .platformUnit => true
   | .nominal => input.isEnum || input.isCharset
   | .primitive | .other => false⟩

theorem nominalZero (isEnum isCharset : Bool) :
    (run ⟨.nominal, isEnum, isCharset⟩).preservesZero = (isEnum || isCharset) := rfl

theorem referenceNull (isEnum isCharset : Bool) :
    (run ⟨.other, isEnum, isCharset⟩).preservesZero = false := rfl

#guard (run ⟨.nullablePrimitive, false, false⟩).preservesZero
#guard (run ⟨.platformPrimitive, false, false⟩).preservesZero
#guard !(run ⟨.primitive, false, false⟩).preservesZero

end ParserProofs.Runtime.NativeNullableZero
