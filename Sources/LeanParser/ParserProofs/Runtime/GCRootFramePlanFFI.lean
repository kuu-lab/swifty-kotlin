import ParserProofs.GCRootFramePlan

set_option warningAsError true

namespace ParserProofs.Runtime.GCRootFramePlanFFI

@[extern "kswiftk_lean_gc_root_parameter_at"]
opaque parameterAt (context ordinal : USize) : UInt32

@[extern "kswiftk_lean_gc_root_expression_at"]
opaque expressionAt (context ordinal : USize) : UInt32

@[extern "kswiftk_lean_gc_root_write_parameter_assignment"]
opaque writeParameterAssignment (context ordinal : USize) (assignment : UInt64) : IO Unit

@[extern "kswiftk_lean_gc_root_write_expression_assignment"]
opaque writeExpressionAssignment (context ordinal : USize) (assignment : UInt64) : IO Unit

def encodeAssignment (target : UInt32) (slot : Nat) : UInt64 :=
  (target.toUInt64 <<< 32) ||| slot.toUInt64

def run (context parameterCount expressionCount : USize) : IO UInt64 := do
  for ordinal in [:parameterCount.toNat] do
    let target := parameterAt context ordinal.toUSize
    let slot := ParserProofs.GCRootFramePlan.parameterSlot ordinal
    writeParameterAssignment context ordinal.toUSize (encodeAssignment target slot)
  for ordinal in [:expressionCount.toNat] do
    let target := expressionAt context ordinal.toUSize
    let slot := ParserProofs.GCRootFramePlan.expressionSlot parameterCount.toNat ordinal
    writeExpressionAssignment context ordinal.toUSize (encodeAssignment target slot)
  return 1

@[export kswiftk_lean_gc_root_frame_plan_compute]
def compute (context parameterCount expressionCount : USize) : IO UInt64 :=
  run context parameterCount expressionCount

end ParserProofs.Runtime.GCRootFramePlanFFI
