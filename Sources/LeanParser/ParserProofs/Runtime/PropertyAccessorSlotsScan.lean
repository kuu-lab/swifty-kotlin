/-
Record-shaped property accessor slot planning for the generated word binding.
Input: startSlot, propertyCount, then per property (mutable, inheritedGetter+1,
inheritedSetter+1). Output: nextSlot followed by per-property (getterSlot,
setterSlot+1) — the original ABI's flat layout. Invalid inputs yield valid = 0.
-/
import ParserProofs.PropertyAccessorSlots

namespace ParserProofs.Runtime.PropertyAccessorSlotsScan

structure Input where
  values : Array UInt64

structure Result where
  valid : UInt8
  output : Array UInt64

private def inputAt (values : Array UInt64) (index : Nat) : UInt64 :=
  if h : index < values.size then values[index] else 0

private def decodeOptional (word : UInt64) : Option Nat :=
  if word == 0 then none else some (word.toNat - 1)

private def encodeOptional : Option Nat → UInt64
  | none => 0
  | some slot => UInt64.ofNat (slot + 1)

-- @describe word
def run (input : Input) : Result :=
  let values := input.values
  if values.size < 2 then ⟨0, #[]⟩ else
  let startSlot := (inputAt values 0).toNat
  let propertyCount := (inputAt values 1).toNat
  if values.size != 2 + 3 * propertyCount then ⟨0, #[]⟩ else
  let inputs := (List.range propertyCount).map fun index =>
    let base := 2 + index * 3
    ({ inheritedGetterSlot := decodeOptional (inputAt values (base + 1)),
       inheritedSetterSlot := decodeOptional (inputAt values (base + 2)),
       mutable := inputAt values base != 0 } : ParserProofs.PropertyAccessorSlots.AccessorInput)
  let plan := ParserProofs.PropertyAccessorSlots.plan inputs startSlot
  let rows := plan.assignments.flatMap fun assignment =>
    [UInt64.ofNat assignment.getterSlot, encodeOptional assignment.setterSlot]
  ⟨1, ([UInt64.ofNat plan.nextSlot] ++ rows).toArray⟩

end ParserProofs.Runtime.PropertyAccessorSlotsScan
