import ParserProofs.FlatStringArgument

set_option warningAsError true

namespace ParserProofs.Runtime.FlatStringArgumentFFI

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

def encodeSlot : FlatSlot → List UInt64
  | .single a => [1, UInt64.ofNat a, 0]
  | .field a f => [4, UInt64.ofNat a, UInt64.ofNat f]

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count then
    return (18446744073709551615 : UInt64)
  let isString := (List.range count).map fun index => inputAt values (1 + index) != 0
  let plan := expandArguments isString
  let encoded := plan.flatMap encodeSlot
  writeAll context ([UInt64.ofNat plan.length] ++ encoded)

@[export kswiftk_lean_flat_string_argument_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.FlatStringArgumentFFI
