import ParserProofs.GCRootClearance

set_option warningAsError true

namespace ParserProofs.Runtime.GCRootClearanceFFI

@[extern "kswiftk_lean_gcroot_clearance_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_gcroot_clearance_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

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
  (List.range count).map fun index => (values.getD (start + index) 0).toNat

def readNatArray (context : USize) (offset count : Nat) : IO (Array Nat) := do
  let mut values := Array.replicate count 0
  for index in List.range count do
    let value := (readInput context (UInt64.ofNat (offset + index))).toNat
    values := values.modify index (fun _ => value)
  return values

def readBoolArray (context : USize) (offset count : Nat) : IO (Array Bool) := do
  let mut values := Array.replicate count false
  for index in List.range count do
    let value := readInput context (UInt64.ofNat (offset + index)) != 0
    values := values.modify index (fun _ => value)
  return values

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 3 then
    return (18446744073709551615 : UInt64)
  let rootCount := (values.getD 0 0).toNat
  let candidateCount := (values.getD 1 0).toNat
  let valueCount := (values.getD 2 0).toNat
  if inputCount.toNat != 3 + candidateCount + valueCount * 2 then
    return (18446744073709551615 : UInt64)
  let candidates := natSlice values 3 candidateCount
  let live ← readBoolArray context (3 + candidateCount) valueCount
  let slots ← readNatArray context (3 + candidateCount + valueCount) valueCount
  let plan := ParserProofs.GCRootClearance.clearancePlan candidates live slots rootCount
  writeAll context ([UInt64.ofNat plan.length] ++ plan.map UInt64.ofNat)

@[export kswiftk_lean_gcroot_clearance_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.GCRootClearanceFFI
