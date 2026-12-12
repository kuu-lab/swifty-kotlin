import ParserProofs.Runtime.ReifiedTypeTokenCapture

namespace ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI

open ParserProofs.Runtime.ReifiedTypeTokenCapture

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

@[export kswiftk_lean_reified_type_token_capture_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  let mut words := #[]
  for index in [:inputCount.toNat] do
    words := words.push (readInput context index.toUInt64)
  let some output := run words | return failure
  let mut written : UInt64 := 0
  for symbol in output do
    writeOutput context written (UInt64.ofNat symbol.toNat)
    written := written + 1
  return written

end ParserProofs.Runtime.ReifiedTypeTokenCaptureFFI
