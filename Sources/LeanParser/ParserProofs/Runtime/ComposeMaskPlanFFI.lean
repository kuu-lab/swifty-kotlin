import ParserProofs.ComposeMaskPlan

set_option warningAsError true

namespace ParserProofs.Runtime.ComposeMaskPlanFFI

@[extern "kswiftk_lean_compose_mask_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_compose_mask_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat != 3 then
    return (18446744073709551615 : UInt64)
  let paramCount := (readInput context 0).toNat
  let hasDefault := readInput context 1 != 0
  let maskCount := (readInput context 2).toNat
  match ParserProofs.composeMaskPlan paramCount hasDefault maskCount with
  | some (changes, defaults) =>
    writeOutput context 0 (UInt64.ofNat changes)
    writeOutput context 1 (UInt64.ofNat defaults)
    return 2
  | none =>
    return 0

@[export kswiftk_lean_compose_mask_plan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.ComposeMaskPlanFFI
