import ParserProofs.InterfaceMethodSelection

set_option warningAsError true

namespace ParserProofs.Runtime.InterfaceMethodSelectionFFI

@[extern "kswiftk_lean_interface_method_selection_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_interface_method_selection_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def buildRows (keyCount width : Nat) (cells : List UInt64) : List (List UInt64) :=
  match keyCount with
  | 0 => []
  | remaining + 1 =>
    match cells with
    | [] => []
    | _ => cells.take width :: buildRows remaining width (cells.drop width)

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let keyCount := (inputAt values 0).toNat
  let ownerCount := (inputAt values 1).toNat
  if inputCount.toNat != 2 + keyCount * ownerCount then
    return (18446744073709551615 : UInt64)
  let cells := values.drop 2
  let rows := buildRows keyCount ownerCount cells
  let matrix := rows.map fun row => row.map fun cell => cell != 0
  let selection := ParserProofs.selectOwners matrix
  let encoded := selection.map fun owner =>
    match owner with
    | some index => UInt64.ofNat index
    | none => (18446744073709551615 : UInt64)
  writeAll context encoded

@[export kswiftk_lean_interface_method_selection_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.InterfaceMethodSelectionFFI
