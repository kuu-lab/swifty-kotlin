import ParserProofs.FunctionSubtype

set_option warningAsError true

namespace ParserProofs.Runtime.FunctionSubtypeFFI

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

/-- Input: structural flags (bit 0 callableReferenceMismatch, bit 1 countsEqual,
    bit 2 suspendEqual, bit 3 nullabilityOk), then returnCovariant bit, then
    paramCount, then per-parameter contravariant bit. Output: 1 cell 0/1. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 3 then
    return (18446744073709551615 : UInt64)
  let flags := inputAt values 0
  let bit (n : UInt64) := (flags / n) % 2 == 1
  let returnCovariant := inputAt values 1 != 0
  let paramCount := (inputAt values 2).toNat
  if inputCount.toNat != 3 + paramCount then
    return (18446744073709551615 : UInt64)
  let params := (List.range paramCount).map fun index => inputAt values (3 + index) != 0
  let accepted := functionSubtypeAccepted
    (bit 1) (bit 2) (bit 4) (bit 8) params returnCovariant
  writeOutput context 0 (if accepted then 1 else 0)
  return 1

@[export kswiftk_lean_function_subtype_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.FunctionSubtypeFFI
