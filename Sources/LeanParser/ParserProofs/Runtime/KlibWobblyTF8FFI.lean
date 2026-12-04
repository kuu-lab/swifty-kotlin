import ParserProofs.KlibWobblyTF8

set_option warningAsError true

namespace ParserProofs.Runtime.KlibWobblyTF8FFI

open ParserProofs.KlibWobblyTF8

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def errorCode : DecodeError → UInt64
  | .invalidLeadingByte => 1
  | .truncated => 2
  | .invalidContinuationByte => 3
  | .invalidCodePoint => 4

/-- Input words are the WobblyTF8 bytes of one IR string-table entry.
    Output is `[0, unitCount, units...]` on success, or `[errorCode]` for the
    malformed-input categories used by the product decoder. -/
@[export kswiftk_lean_klib_wobblytf8_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut bytes := []
  for index in List.range inputCount.toNat do
    let word := readInput context (UInt64.ofNat index)
    if word > 255 then
      throw (IO.userError "wobblytf8 input is not a byte sequence")
    bytes := word.toNat :: bytes
  match decodeWobbly bytes.reverse with
  | .ok units =>
      writeAll context ([0, UInt64.ofNat units.length] ++ units.map UInt64.ofNat)
  | .error error =>
      writeAll context [errorCode error]

end ParserProofs.Runtime.KlibWobblyTF8FFI
