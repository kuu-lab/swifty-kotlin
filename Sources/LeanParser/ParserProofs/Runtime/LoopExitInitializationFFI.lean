import ParserProofs.LoopExitInitialization

set_option warningAsError true

namespace ParserProofs.Runtime.LoopExitInitializationFFI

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

/-- Input: `[count, exit₀, …]` — per-exit 1 when the variable is present and
    initialized on that exit. Output: 1 confirmed, 0 defeated. -/
def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count then
    return (18446744073709551615 : UInt64)
  let exits := (List.range count).map fun index => inputAt values (1 + index) == 1
  let verdict : UInt64 := if confirmedAtExits exits then 1 else 0
  writeOutput context 0 verdict
  return 1

@[export kswiftk_lean_loop_exit_initialization_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.LoopExitInitializationFFI
