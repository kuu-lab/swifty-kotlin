import ParserProofs.PropertyAccessorSlots

set_option warningAsError true

namespace ParserProofs.Runtime.PropertyAccessorSlotsFFI

@[extern "kswiftk_lean_propaccessor_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_propaccessor_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def natAt (values : List UInt64) (index : Nat) : Nat :=
  (inputAt values index).toNat

def decodeOptional (word : UInt64) : Option Nat :=
  if word == 0 then none else some (word.toNat - 1)

def encodeOptional : Option Nat → UInt64
  | none => 0
  | some slot => UInt64.ofNat (slot + 1)

def encodeAssignments : List ParserProofs.PropertyAccessorSlots.AccessorAssignment → List UInt64
  | [] => []
  | assignment :: rest =>
      UInt64.ofNat assignment.getterSlot :: encodeOptional assignment.setterSlot :: encodeAssignments rest

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let startSlot := natAt values 0
  let propertyCount := natAt values 1
  if inputCount.toNat != 2 + 3 * propertyCount then
    return (18446744073709551615 : UInt64)
  let inputs := (List.range propertyCount).map fun index =>
    let base := 2 + index * 3
    ({ inheritedGetterSlot := decodeOptional (inputAt values (base + 1)),
       inheritedSetterSlot := decodeOptional (inputAt values (base + 2)),
       mutable := inputAt values base != 0 } : ParserProofs.PropertyAccessorSlots.AccessorInput)
  let plan := ParserProofs.PropertyAccessorSlots.plan inputs startSlot
  writeAll context (UInt64.ofNat plan.nextSlot :: encodeAssignments plan.assignments)

@[export kswiftk_lean_propaccessor_slots_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.PropertyAccessorSlotsFFI
