import ParserProofs.ExceptionGuard

set_option warningAsError true

namespace ParserProofs.Runtime.ExceptionGuardFFI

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

def optional (values : List UInt64) (presentIndex valueIndex : Nat) : Option Nat :=
  if inputAt values presentIndex != 0 then some (inputAt values valueIndex).toNat else none

def readHandlers (values : List UInt64) (count : Nat) : List ExceptionHandlerInput :=
  (List.range count).map fun i =>
    let base := 1 + i * 7
    { startPc := optional values base (base + 1)
      endPc := optional values (base + 2) (base + 3)
      handlerPc := optional values (base + 4) (base + 5)
      typeIndex := (inputAt values (base + 6)).toNat }

def encodeEntry (entry : ExceptionTableEntry) : List UInt64 :=
  [UInt64.ofNat entry.startPc, UInt64.ofNat entry.endPc, UInt64.ofNat entry.handlerPc, UInt64.ofNat entry.typeIndex]

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count * 7 then
    return (18446744073709551615 : UInt64)
  let handlers := readHandlers values count
  match planTable handlers with
  | none => writeAll context [1]
  | some entries => writeAll context ([0, UInt64.ofNat entries.length] ++ entries.flatMap encodeEntry)

@[export kswiftk_lean_exception_guard_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ExceptionGuardFFI
