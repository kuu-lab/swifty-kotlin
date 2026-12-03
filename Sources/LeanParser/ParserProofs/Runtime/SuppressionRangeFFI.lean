import ParserProofs.SuppressionRange

set_option warningAsError true

namespace ParserProofs.Runtime.SuppressionRangeFFI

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

/-- Input: `[count, qfile, qstart, qend, qsev, per-entry file start end constraint…]`.
    Output: 1 suppressed, 0 not. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 5 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 5 + 4 * count then
    return (18446744073709551615 : UInt64)
  let qfile := (inputAt values 1).toNat
  let qstart := (inputAt values 2).toNat
  let qend := (inputAt values 3).toNat
  let qsev := (inputAt values 4).toNat
  let entries := (List.range count).map fun index =>
    (⟨(inputAt values (5 + 4 * index)).toNat,
      (inputAt values (5 + 4 * index + 1)).toNat,
      (inputAt values (5 + 4 * index + 2)).toNat,
      (inputAt values (5 + 4 * index + 3)).toNat⟩ : SuppressionEntry)
  let verdict : UInt64 := if suppressionApplies entries qfile qstart qend qsev then 1 else 0
  writeOutput context 0 verdict
  return 1

@[export kswiftk_lean_suppression_range_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SuppressionRangeFFI
