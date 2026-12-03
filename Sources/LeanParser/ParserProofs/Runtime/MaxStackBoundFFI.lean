import ParserProofs.MaxStackBound

set_option warningAsError true

namespace ParserProofs.Runtime.MaxStackBoundFFI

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

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let base := (inputAt values 0).toNat
  let count := (inputAt values 1).toNat
  if inputCount.toNat != 2 + count then
    return (18446744073709551615 : UInt64)
  let widths := (List.range count).map fun index => (inputAt values (2 + index)).toNat
  writeOutput context 0 (UInt64.ofNat (siteRequirement base widths))
  return 1

@[export kswiftk_lean_max_stack_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.MaxStackBoundFFI
