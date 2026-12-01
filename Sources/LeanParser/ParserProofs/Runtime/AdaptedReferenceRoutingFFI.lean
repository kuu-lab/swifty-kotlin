import ParserProofs.AdaptedReferenceRouting

set_option warningAsError true

namespace ParserProofs.Runtime.AdaptedReferenceRoutingFFI

@[extern "kswiftk_lean_adapted_reference_routing_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_adapted_reference_routing_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def readValues (context : USize) (count : Nat) : IO (List UInt64) := do
  let mut values := []
  for index in List.range count do
    values := readInput context (UInt64.ofNat index) :: values
  return values.reverse

def inputAt (values : List UInt64) (index : Nat) : UInt64 :=
  values.getD index 0

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def encodeKind : ParserProofs.RouteKind → UInt64
  | .missingDefault => 0
  | .varargSpread => 1
  | .varargArray => 2
  | .direct => 3
  | .unfilled => 4

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 2 then
    return (18446744073709551615 : UInt64)
  let inputCountInputs := (inputAt values 0).toNat
  let paramCount := (inputAt values 1).toNat
  if inputCount.toNat != 2 + inputCountInputs + paramCount then
    return (18446744073709551615 : UInt64)
  let targetOf := fun input =>
    let cell := inputAt values (2 + input)
    if cell == 0 then none else some (cell.toNat - 1)
  let hasDefaultAt := fun param =>
    inputAt values (2 + inputCountInputs + param) &&& 1 != 0
  let isVarargAt := fun param =>
    inputAt values (2 + inputCountInputs + param) &&& 2 != 0
  let routes := (List.range paramCount).map fun param =>
    encodeKind (ParserProofs.routeParam targetOf inputCountInputs hasDefaultAt isVarargAt param)
  writeAll context routes

@[export kswiftk_lean_adapted_reference_routing_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.AdaptedReferenceRoutingFFI
