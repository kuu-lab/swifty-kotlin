import ParserProofs.LSPEditRange

/-!
FFI wrapper for the LSP edit range selection.

Input words: `[count, cls0, flags0, start0, end0, cls1, flags1, ...]` with
`flags = fileMatch + 2*inRange + 4*gapWS`.

Override output: `[status, insertionPos]` — status 1 success, 0 no match.
Const output: `[status, removalStart, removalEnd]` — same status convention.
-/
namespace ParserProofs.Runtime.LSPEditRangeFFI

open ParserProofs

@[extern "kswiftk_lean_lsp_edit_range_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_lsp_edit_range_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def readTokens (context : USize) (count : Nat) : IO (List LSPEditToken) := do
  let mut tokens : List LSPEditToken := []
  for i in [0:count] do
    let base := 1 + 4 * i
    let cls := (readWord context (UInt64.ofNat base)).toNat
    let flags := (readWord context (UInt64.ofNat (base + 1))).toNat
    let startPos := (readWord context (UInt64.ofNat (base + 2))).toNat
    let endPos := (readWord context (UInt64.ofNat (base + 3))).toNat
    tokens := ⟨cls, flags % 2, (flags / 2) % 2, (flags / 4) % 2, startPos, endPos⟩ :: tokens
  return tokens.reverse

private def inputValid (context : USize) (inputCount : UInt64) : IO (Option Nat) := do
  if inputCount < 1 then
    return none
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + 4 * count) then
    return none
  return some count

@[export kswiftk_lean_lsp_override_insertion_compute]
def computeOverride (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  match (← inputValid context inputCount) with
  | none => return failure
  | some count =>
    let tokens ← readTokens context count
    match overrideInsertion tokens with
    | none =>
      writeWord context 0
      return 1
    | some pos =>
      writeWord context 1
      writeWord context (UInt64.ofNat pos)
      return 2

@[export kswiftk_lean_lsp_const_removal_compute]
def computeConst (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  match (← inputValid context inputCount) with
  | none => return failure
  | some count =>
    let tokens ← readTokens context count
    match constRemoval tokens with
    | none =>
      writeWord context 0
      return 1
    | some (startPos, endPos) =>
      writeWord context 1
      writeWord context (UInt64.ofNat startPos)
      writeWord context (UInt64.ofNat endPos)
      return 3

end ParserProofs.Runtime.LSPEditRangeFFI
