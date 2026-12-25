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

-- @describe scalar ParserProofs.Runtime.JVMPropertySignature.run
def run (input : Input) : Result :=
  ⟨(selectField input).code, input.hasAnnotationsMethod,
    if input.isConst = 0 ∧ input.hasGetter ≠ 0 then 1 else 0, input.hasSetterReference⟩

end ParserProofs.Runtime.JVMPropertySignature

namespace ParserProofs.Runtime.JVMDataClassPropertyPlan

inductive Equality where
  | ordinary | floatingCompare

inductive Hashing where
  | object | objectArray | primitiveArray | primitiveWrapper | unsignedWrapper

structure Input where
  descriptorHead : UInt8
  descriptorNext : UInt8
  isUnsigned : UInt8

structure Result where
  equality : UInt8
  hashing : UInt8

private def equalityFor (head : Char) : Equality :=
  if head == 'F' || head == 'D' then .floatingCompare else .ordinary

private def hashingFor (head next : Char) (isUnsigned : Bool) : Hashing :=
  if head == '[' then
    if next == 'L' || next == '[' then .objectArray else .primitiveArray
  else if head == 'L' || head == 'V' then .object
  else if isUnsigned then .unsignedWrapper else .primitiveWrapper

private def Equality.tag : Equality → UInt8
  | .ordinary => 0
  | .floatingCompare => 1

private def Hashing.tag : Hashing → UInt8
  | .object => 0
  | .objectArray => 1
  | .primitiveArray => 2
  | .primitiveWrapper => 3
  | .unsignedWrapper => 4

-- @describe scalar ParserProofs.Runtime.JVMDataClassPropertyPlan.run
def run (input : Input) : Result :=
  let head := Char.ofNat input.descriptorHead.toNat
  let next := Char.ofNat input.descriptorNext.toNat
  ⟨(equalityFor head).tag, (hashingFor head next (input.isUnsigned != 0)).tag⟩

theorem floatingEquality (head : Char) :
    equalityFor head = .floatingCompare ↔ head = 'F' ∨ head = 'D' := by
  by_cases float : head = 'F' <;> by_cases double : head = 'D' <;>
    simp [equalityFor, float, double]

theorem arrayHashingIgnoresUnsigned (next : Char) (isUnsigned : Bool) :
    hashingFor '[' next isUnsigned = hashingFor '[' next false := by
  simp [hashingFor]

theorem arrayUsesObjectOverload (next : Char) (isUnsigned : Bool) :
    hashingFor '[' next isUnsigned = .objectArray ↔ next = 'L' ∨ next = '[' := by
  by_cases reference : next = 'L' <;> by_cases nested : next = '[' <;>
    simp [hashingFor, reference, nested]

theorem boxedHashing (next : Char) (isUnsigned : Bool) :
    hashingFor 'L' next isUnsigned = .object := rfl

theorem unboxedHashing (head next : Char) (isUnsigned : Bool)
    (array : head ≠ '[') (reference : head ≠ 'L') (void : head ≠ 'V') :
    hashingFor head next isUnsigned = (if isUnsigned then .unsignedWrapper else .primitiveWrapper) := by
  simp [hashingFor, array, reference, void]

end ParserProofs.Runtime.JVMDataClassPropertyPlan
