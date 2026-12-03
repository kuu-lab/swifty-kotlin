import ParserProofs.StringBodyScan

/-!
FFI wrapper for the regular-string body scan.

Input words: `[count, word(0), ..., word(count-1)]` — the byte words of the
string body starting just after the opening quote.
Output words: `[terminated, consumed, eventCount, per event (type, start, end)]`.
-/
namespace ParserProofs.Runtime.StringBodyScanFFI

open ParserProofs

@[extern "kswiftk_lean_string_body_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_string_body_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_string_body_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + count) then
    return failure
  let mut words : List Nat := []
  for i in [0:count] do
    words := (readWord context (UInt64.ofNat (1 + i))).toNat :: words
  let outcome := sbScanBody words.reverse
  writeWord context (if outcome.terminated then 1 else 0)
  writeWord context (UInt64.ofNat outcome.consumed)
  writeWord context (UInt64.ofNat outcome.events.length)
  for (ty, s, e) in outcome.events do
    writeWord context (UInt64.ofNat ty)
    writeWord context (UInt64.ofNat s)
    writeWord context (UInt64.ofNat e)
  return UInt64.ofNat (3 + 3 * outcome.events.length)

end ParserProofs.Runtime.StringBodyScanFFI
