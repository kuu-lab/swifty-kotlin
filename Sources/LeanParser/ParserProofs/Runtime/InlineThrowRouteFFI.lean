import ParserProofs.InlineThrowRoute

set_option warningAsError true

namespace ParserProofs.Runtime.InlineThrowRouteFFI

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

def instrOfUInt64 : UInt64 → ThrowInstr
  | 1 => .beginGuard
  | 2 => .endGuard
  | 3 => .callUnprotected
  | 4 => .virtualUnprotected
  | 5 => .rethrow
  | _ => .other

def actionToUInt64 : RouteAction → UInt64
  | .pass => 0
  | .routeCall => 1
  | .routeRethrow => 2

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let values ← readValues context inputCount.toNat
  if inputCount.toNat < 1 then
    return (18446744073709551615 : UInt64)
  let count := (inputAt values 0).toNat
  if inputCount.toNat != 1 + count then
    return (18446744073709551615 : UInt64)
  let instructions := (List.range count).map fun index => instrOfUInt64 (inputAt values (1 + index))
  let actions := routeScan instructions 0
  writeAll context (actions.map actionToUInt64)

@[export kswiftk_lean_inline_throw_route_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.InlineThrowRouteFFI
