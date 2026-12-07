import ParserProofs.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.Runtime.ExternalCalleeNamesFFI

open ParserProofs.ExternalCalleeNames

@[export kswiftk_lean_parser_callee_entry_key]
def entryKeyFrom (rawKey canonicalStringLengthKey kind argumentCount : UInt64) : UInt64 :=
  UInt64.ofNat (effectiveEntryKey rawKey.toNat canonicalStringLengthKey.toNat
    (decodeCalleeKind kind) argumentCount.toNat)


@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/- Input rows are (raw key, callee kind, argument count) for direct calls only.
   Key 0 is reserved for the canonical string-length name.
   Output rows are (effective key, maximum argument count) in arbitrary order. -/
@[export kswiftk_lean_callee_max_argument_counts_compute]
def computeMaxArgumentCounts (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  if total % 3 != 0 then
    throw (IO.userError "External callee argument counts expects complete call rows")
  let mut maxima : Std.HashMap Nat Nat := {}
  for row in [:total / 3] do
    let offset := UInt64.ofNat (row * 3)
    let rawKey := (readInput context offset).toNat
    let kind := decodeCalleeKind (readInput context (offset + 1))
    let argumentCount := (readInput context (offset + 2)).toNat
    maxima := recordArgumentCount maxima rawKey 0 kind argumentCount
  let mut written : UInt64 := 0
  for (key, count) in maxima do
    writeOutput context written (UInt64.ofNat key)
    writeOutput context (written + 1) (UInt64.ofNat count)
    written := written + 2
  return written

end ParserProofs.Runtime.ExternalCalleeNamesFFI
