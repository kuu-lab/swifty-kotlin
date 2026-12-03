import ParserProofs.SpillSlotLayout

set_option warningAsError true

namespace ParserProofs.Runtime.SpillSlotLayoutFFI

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

open ParserProofs

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

/-- Input layout: `[count, expr₀, …]` where the expr values are opaque ids.
    Output: one slot index per expression in input order, computed by the
    verified `assignSlots`. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count then
    return (18446744073709551615 : UInt64)
  let exprs := (List.range count).map fun index => inputAt values (1 + index)
  let slots := assignSlots exprs
  for pair in slots.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1.2.toUInt64
  return UInt64.ofNat slots.length

@[export kswiftk_lean_spill_slot_layout_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SpillSlotLayoutFFI
