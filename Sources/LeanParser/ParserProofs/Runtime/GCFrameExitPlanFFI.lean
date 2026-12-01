import ParserProofs.GCFrameExitPlan

set_option warningAsError true

namespace ParserProofs.Runtime.GCFrameExitPlanFFI

@[extern "kswiftk_lean_gcframe_exit_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_gcframe_exit_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

def eventCode : ParserProofs.GCFrameExitPlan.FrameExitEvent → UInt64
  | .frameLeave => 0
  | .shadowPop => 1
  | .stackTraceExit => 2
  | .returnValue => 3

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount != 3 then
    return (18446744073709551615 : UInt64)
  let rootFrameInstalled := readInput context 0 != 0
  let handoffReturn := readInput context 1 != 0
  let exceptional := readInput context 2 != 0
  let plan := ParserProofs.GCFrameExitPlan.plan rootFrameInstalled handoffReturn exceptional
  let events := plan.events.map eventCode
  writeAll context ([
    UInt64.ofNat plan.rootFrameExitCount,
    if plan.handoffPendingRoot then 1 else 0,
    UInt64.ofNat events.length
  ] ++ events)

@[export kswiftk_lean_gcframe_exit_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.GCFrameExitPlanFFI
