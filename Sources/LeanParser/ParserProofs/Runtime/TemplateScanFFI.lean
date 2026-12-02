import ParserProofs.TemplateScan

/-!
FFI wrapper for the template-expression brace-depth scan.

Input words: `[count, pos, depth, byte(0), ..., byte(count-1)]` — the raw bytes
of the remaining input starting at `pos`, with the current brace `depth`.
Output words: `[stopReason, depthAtStop, eventCount, per event (type, start, end)]`
where stopReason 0 = pause, 1 = terminal.
-/
namespace ParserProofs.Runtime.TemplateScanFFI

open ParserProofs

@[extern "kswiftk_lean_template_scan_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_template_scan_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_template_scan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 3 then
    return failure
  let count := (readWord context 0).toNat
  let pos := (readWord context 1).toNat
  let depth := (readWord context 2).toNat
  if inputCount < UInt64.ofNat (3 + count) then
    return failure
  let mut bytes : List UInt8 := []
  for i in [0:count] do
    let w := readWord context (UInt64.ofNat (3 + i))
    bytes := UInt8.ofNat (w.toNat % 256) :: bytes
  let outcome := tsScanBody bytes.reverse pos depth
  match outcome with
  | .pause d events =>
      writeWord context 0
      writeWord context (UInt64.ofNat d)
      writeWord context (UInt64.ofNat events.length)
      for (ty, s, e) in events do
        writeWord context (UInt64.ofNat ty)
        writeWord context (UInt64.ofNat s)
        writeWord context (UInt64.ofNat e)
      return UInt64.ofNat (3 + 3 * events.length)
  | .terminal events =>
      writeWord context 1
      writeWord context 0
      writeWord context (UInt64.ofNat events.length)
      for (ty, s, e) in events do
        writeWord context (UInt64.ofNat ty)
        writeWord context (UInt64.ofNat s)
        writeWord context (UInt64.ofNat e)
      return UInt64.ofNat (3 + 3 * events.length)

end ParserProofs.Runtime.TemplateScanFFI
