import ParserProofs.WhenBranchBodyEnd

/-!
FFI wrapper for the `when` branch-body end scan.

Input words: `[count, word(0), ..., word(count-1)]`.
Output: one word — the zero-based end offset in the supplied token suffix.
-/
namespace ParserProofs.Runtime.WhenBranchBodyEndFFI

open ParserProofs

@[extern "kswiftk_lean_when_branch_body_end_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_when_branch_body_end_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

private def failure : UInt64 := 18446744073709551615

@[export kswiftk_lean_when_branch_body_end_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  let endOffset := wbScanBodyEnd words.reverse
  writeWord context (UInt64.ofNat endOffset)
  return 1

-- Input: [signedBodyEnd, signedStart(0), delimiterWord(0), ...].
@[export kswiftk_lean_when_branch_body_consumed_count_compute]
def computeConsumedCount (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount % 2 != 1 then
    return failure
  let bodyEnd := (readWord context 0).toInt64
  let mut tokens : List (Int64 × Nat) := []
  for i in [0:inputCount.toNat / 2] do
    let position := UInt64.ofNat (2 * i + 1)
    let start := (readWord context position).toInt64
    let word := (readWord context (position + 1)).toNat
    tokens := (start, word) :: tokens
  let consumed := wbScanConsumedCount bodyEnd tokens.reverse
  writeWord context (UInt64.ofNat consumed)
  return 1

end ParserProofs.Runtime.WhenBranchBodyEndFFI
