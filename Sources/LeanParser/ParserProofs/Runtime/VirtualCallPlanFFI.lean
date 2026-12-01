import ParserProofs.VirtualCallPlan

set_option warningAsError true

namespace ParserProofs.Runtime.VirtualCallPlanFFI

@[extern "kswiftk_lean_vcall_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_vcall_write_output"]
opaque writeOutput (context : USize) (value : UInt64) : IO Unit

def selectorOf (kind slot0 slot1 : UInt64) : Option ParserProofs.VirtualCallPlan.DispatchSelector :=
  if kind == 0 then
    some (.vtable slot0.toNat)
  else if kind == 1 then
    some (.itable slot0.toNat slot1.toNat)
  else if kind == 2 then
    some (.itableDynamic slot0.toNat slot1.toNat)
  else
    none

def writeAll (context : USize) (values : List UInt64) : IO Unit := do
  for value in values do
    writeOutput context value

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount != 5 then
    return (18446744073709551615 : UInt64)
  let argumentCount := readInput context 0
  let kind := readInput context 1
  let slot0 := readInput context 2
  let slot1 := readInput context 3
  let appendThrown := readInput context 4 != 0
  match selectorOf kind slot0 slot1 with
  | none => return (18446744073709551615 : UInt64)
  | some selector =>
      let plan := ParserProofs.VirtualCallPlan.plan argumentCount.toNat selector appendThrown
      let positions := plan.argumentPositions.map UInt64.ofNat
      writeAll context ([argumentCount, kind, slot0, slot1, if appendThrown then 1 else 0] ++ positions)
      return UInt64.ofNat (5 + positions.length)

@[export kswiftk_lean_vcall_plan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.VirtualCallPlanFFI
