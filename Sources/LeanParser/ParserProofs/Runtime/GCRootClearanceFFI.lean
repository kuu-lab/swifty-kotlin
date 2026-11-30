import ParserProofs.GCRootClearance

set_option warningAsError true

namespace ParserProofs.Runtime.GCRootClearanceFFI

@[extern "kswiftk_lean_gcroot_clearance_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_gcroot_clearance_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def natAt (values : List UInt64) (index : Nat) : Nat :=
  (inputAt values index).toNat

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def natSlice (values : List UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun index => natAt values (start + index)

def slotEntries (values : List UInt64) (start count : Nat) : List (Nat × Nat) :=
  (List.range count).map fun index =>
    (natAt values (start + index * 2), natAt values (start + index * 2 + 1))

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 4 then
    return (18446744073709551615 : UInt64)
  let rootCount := natAt values 0
  let candidateCount := natAt values 1
  let liveCount := natAt values 2
  let slotCount := natAt values 3
  if inputCount.toNat != 4 + candidateCount + liveCount + slotCount * 2 then
    return (18446744073709551615 : UInt64)
  let candidates := natSlice values 4 candidateCount
  let live := natSlice values (4 + candidateCount) liveCount
  let slots := slotEntries values (4 + candidateCount + liveCount) slotCount
  let plan := ParserProofs.GCRootClearance.clearancePlan candidates live slots rootCount
  writeAll context ([UInt64.ofNat plan.length] ++ plan.map UInt64.ofNat)

@[export kswiftk_lean_gcroot_clearance_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.GCRootClearanceFFI
