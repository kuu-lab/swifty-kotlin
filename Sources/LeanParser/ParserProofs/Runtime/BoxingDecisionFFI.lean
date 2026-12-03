import ParserProofs.BoxingDecision

set_option warningAsError true

namespace ParserProofs.Runtime.BoxingDecisionFFI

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

/-- Input: `[sourceCategory, sourcePrimitive, targetIsPrimitiveNonNull,
    targetPrimitive, targetIsPrimitiveNullable, targetIsNonNullStringStruct]`.
    Output: word 0 = unbox verdict, word 1 = boxing-for-copy verdict. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat != 6 then
    return (18446744073709551615 : UInt64)
  let input : BoxInput :=
    ⟨(inputAt values 0).toNat, (inputAt values 1).toNat,
     inputAt values 2 == 1, (inputAt values 3).toNat,
     inputAt values 4 == 1, inputAt values 5 == 1⟩
  writeOutput context 0 (if needsUnboxing input then 1 else 0)
  writeOutput context 1 (if needsBoxingForCopy input then 1 else 0)
  return 2

@[export kswiftk_lean_boxing_decision_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.BoxingDecisionFFI
