import ParserProofs.KlibOverlapCopy

set_option warningAsError true

namespace ParserProofs.Runtime.KlibOverlapCopyFFI

open ParserProofs.KlibOverlapCopy

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def errorCode : OcError → UInt64
  | .distanceExceedsOutput => 1
  | .outputLimit => 2

/-- Input words are `[length, distance, outputLimit, byteCount, bytes...]`.
    Output is `[0, appendedCount, appended...]` on success or `[errorCode]`. -/
@[export kswiftk_lean_klib_overlap_copy_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat < 4 then
    throw (IO.userError "overlap copy expects length, distance, output limit, and byte count")
  let length := (readInput context 0).toNat
  let distance := (readInput context 1).toNat
  let outputLimit := (readInput context 2).toNat
  let byteCount := (readInput context 3).toNat
  if inputCount.toNat != byteCount + 4 then
    throw (IO.userError "overlap copy input byte count does not match the word count")
  let mut bytes := []
  for index in List.range byteCount do
    let word := readInput context (UInt64.ofNat (index + 4))
    if word > 255 then
      throw (IO.userError "overlap copy input is not a byte sequence")
    bytes := word.toNat :: bytes
  match ocPlan length distance outputLimit bytes.reverse.toArray with
  | .success appended =>
    writeAll context ([0, UInt64.ofNat appended.size] ++ appended.toList.map UInt64.ofNat)
  | .error error =>
    writeAll context [errorCode error]

end ParserProofs.Runtime.KlibOverlapCopyFFI
