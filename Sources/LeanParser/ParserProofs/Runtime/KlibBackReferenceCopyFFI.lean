import ParserProofs.KlibBackReferenceCopy

/-!
FFI wrapper for DEFLATE backward-reference copying.

The host passes the already-emitted output buffer by context, plus the decoded
copy length, distance, and remaining declared output capacity. Success output
is `[0, copiedLength, copiedBytes...]`; `[1]` means the distance is zero or
exceeds the emitted output, and `[2]` means the copy exceeds the remaining
declared output size.
-/

set_option warningAsError true

namespace ParserProofs.Runtime.KlibBackReferenceCopyFFI

open ParserProofs.KlibBackReferenceCopy

@[extern "kswiftk_lean_klib_backref_read_byte"]
opaque readByte (context : USize) (offset : UInt64) : UInt8

@[extern "kswiftk_lean_klib_backref_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/-- Read the needed prefix of the distance-length suffix in forward order.
    A copy never reads original bytes at or after index `length`: positions
    before that are the start of the suffix, and later positions are bytes
    already produced by this copy. Bytes are consumed backwards while
    prepending, so the resulting list has the original output order. -/
private def readTail (context : USize) (start distance : Nat) : IO (List UInt8) := do
  let mut tail : List UInt8 := []
  for index in [:distance] do
    let offset := start + (distance - 1 - index)
    tail := (readByte context (UInt64.ofNat offset)) :: tail
  return tail

private def writeAll (context : USize) (values : List UInt64) : IO UInt64 := do
  for pair in values.zipIdx do
    writeOutput context (UInt64.ofNat pair.2) pair.1
  return UInt64.ofNat values.length

private def writeError (context : USize) (code : UInt64) : IO UInt64 := do
  writeOutput context 0 code
  return 1

@[export kswiftk_lean_klib_backref_copy_compute]
def compute (context : USize) (outputCount length distance remaining : UInt64) : IO UInt64 := do
  let outputCount := outputCount.toNat
  let length := length.toNat
  let distance := distance.toNat
  let remaining := remaining.toNat
  match validateBackref outputCount length distance remaining with
  | .error .distanceExceedsOutput =>
    writeError context 1
  | .error .outputLimit =>
    writeError context 2
  | .ok () =>
    let windowLength := min distance length
    let tail ← readTail context (outputCount - distance) windowLength
    let copied := copyBytes tail length
    writeAll context ([0, UInt64.ofNat copied.length] ++ copied.map (fun byte => UInt64.ofNat byte.toNat))

end ParserProofs.Runtime.KlibBackReferenceCopyFFI
