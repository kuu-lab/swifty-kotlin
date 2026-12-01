import ParserProofs.SuspendArgumentReshape

set_option warningAsError true

namespace ParserProofs.Runtime.SuspendArgumentReshapeFFI

@[extern "kswiftk_lean_suspend_argument_reshape_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_suspend_argument_reshape_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat != 2 then
    return (18446744073709551615 : UInt64)
  let argCount := (readInput context 0).toNat
  let masks := (readInput context 1).toNat
  let indices := ParserProofs.reshapeSuspendArgIndices argCount masks
  for pair in indices.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) (UInt64.ofNat pair.1)
  return UInt64.ofNat indices.length

@[export kswiftk_lean_suspend_argument_reshape_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SuspendArgumentReshapeFFI
