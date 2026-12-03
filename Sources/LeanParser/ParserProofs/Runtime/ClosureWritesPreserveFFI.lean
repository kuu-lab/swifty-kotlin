import ParserProofs.ClosureWritesPreserve

set_option warningAsError true

namespace ParserProofs.Runtime.ClosureWritesPreserveFFI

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

/-- Input: `[count, flags₀, …]` — per-write bits: 0 deferred, 1 hasValue,
    2 capturesEmpty, 3 typeOk, 4 subtypeOk. Output: 1 preserve, 0 not. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count then
    return (18446744073709551615 : UInt64)
  let writes := (List.range count).map fun index =>
    let flags := inputAt values (1 + index)
    (⟨flags % 2 == 1, (flags / 2) % 2 == 1, (flags / 4) % 2 == 1,
      (flags / 8) % 2 == 1, (flags / 16) % 2 == 1⟩ : WriteEvidence)
  let verdict : UInt64 := if closureWritesPreserve writes then 1 else 0
  writeOutput context 0 verdict
  return 1

@[export kswiftk_lean_closure_writes_preserve_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ClosureWritesPreserveFFI
