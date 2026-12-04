import ParserProofs.KlibDynamicCodeLengths

set_option warningAsError true

namespace ParserProofs.Runtime.KlibDynamicCodeLengthsFFI

open ParserProofs.KlibDynamicCodeLengths

@[extern "kswiftk_lean_word_plan_read_input"]
opaque dclReadInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque dclWriteOutput (context : USize) (index value : UInt64) : IO Unit

private def dclWriteAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    dclWriteOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def dclErrorWire : DclError → List UInt64
  | .repeatWithNoPreviousLength => [1]
  | .repeatOverflow => [2]
  | .zeroOverflow => [3]
  | .invalidSymbol symbol => [4, UInt64.ofNat symbol]

/-- Input words are `[targetCount, position, previousLength, symbol, extraBits]`.
    Output is `[0, appendedCount, appended...]` on success or an error code
    (`1` no previous length, `2` repeat overflow, `3` zero repeat overflow,
    `4` invalid symbol followed by the symbol). -/
@[export kswiftk_lean_klib_dynamic_code_length_compute]
def dclCompute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount != 5 then
    throw (IO.userError "dynamic code-length expansion expects five input words")
  let target := (dclReadInput context 0).toNat
  let position := (dclReadInput context 1).toNat
  let previous := (dclReadInput context 2).toNat
  let symbol := (dclReadInput context 3).toNat
  let extra := (dclReadInput context 4).toNat
  match dclExpand target position previous symbol extra with
  | .success appended =>
    dclWriteAll context ([0, UInt64.ofNat appended.length] ++ appended.map UInt64.ofNat)
  | .error error =>
    dclWriteAll context (dclErrorWire error)

end ParserProofs.Runtime.KlibDynamicCodeLengthsFFI
