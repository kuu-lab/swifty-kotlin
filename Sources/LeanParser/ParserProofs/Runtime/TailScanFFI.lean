import ParserProofs.TailScan

/-!
FFI wrapper for declaration/statement tail-scan decisions.

Input words: `[mode, tokenBits, nextTokenBits, stateBits, oracleBits]`.
Modes: 0 pre-consumption, 1 post-consumption, 2 final progress fallback.
Output: one word — the encoded PTSAction.
-/
namespace ParserProofs.Runtime.TailScanFFI

open ParserProofs

@[extern "kswiftk_lean_tail_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_tail_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_tail_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 5 then
    return failure
  let mode := (readWord context 0).toNat
  let token := (readWord context 1).toNat
  let next := (readWord context 2).toNat
  let state := (readWord context 3).toNat
  let oracle := (readWord context 4).toNat
  let input := ptsDecodeInput token next state oracle
  writeWord context (UInt64.ofNat (ptsEncodeAction (ptsDecision mode input)))
  return 1

end ParserProofs.Runtime.TailScanFFI
