namespace ParserProofs.Runtime.JVMPropertySignature

inductive FieldSource where
  | none
  | delegateField
  | backingField
  | relocatedField
  | constant
  deriving DecidableEq

structure Input where
  hasDelegateField : UInt8
  hasBackingField : UInt8
  hasRelocatedField : UInt8
  isConst : UInt8
  hasAnnotationsMethod : UInt8
  hasGetter : UInt8
  hasSetterReference : UInt8

structure Result where
  fieldSource : UInt8
  emitAnnotationsMethod : UInt8
  emitGetter : UInt8
  emitSetter : UInt8

def selectField (input : Input) : FieldSource :=
  if input.hasDelegateField ≠ 0 then .delegateField
  else if input.hasBackingField ≠ 0 then .backingField
  else if input.hasRelocatedField ≠ 0 then .relocatedField
  else if input.isConst ≠ 0 then .constant
  else .none

def FieldSource.code : FieldSource → UInt8
  | .none => 0
  | .delegateField => 1
  | .backingField => 2
  | .relocatedField => 3
  | .constant => 4

-- @describe scalar
def run (input : Input) : Result :=
  ⟨(selectField input).code, input.hasAnnotationsMethod,
    if input.isConst = 0 ∧ input.hasGetter ≠ 0 then 1 else 0, input.hasSetterReference⟩

end ParserProofs.Runtime.JVMPropertySignature
