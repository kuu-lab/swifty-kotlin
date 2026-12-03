import ParserProofs.UnclosedStatementDelimiter

set_option warningAsError true

/-! FFI wrapper for the unclosed statement delimiter scan.
Input words: `[count, word...]`; output: one boolean word. -/
namespace ParserProofs.Runtime.UnclosedStatementDelimiterFFI

open ParserProofs

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeWord (context : USize) (index value : UInt64) : IO Unit

@[export kswiftk_lean_unclosed_statement_delimiter_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount != UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  writeWord context 0 (if usdScanWords words.reverse then 1 else 0)
  return 1

end ParserProofs.Runtime.UnclosedStatementDelimiterFFI
