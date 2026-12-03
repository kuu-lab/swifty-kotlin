import ParserProofs.StdlibTemplate

/-!
FFI wrapper for the stdlib template expansion plan.

Input words: `[lineCount, cls, typeCount, t0..t15, flags, ...]` — 19 words
per line (16 fixed type slots).
Output words on success: `[1, role0, mask0, keeps0, role1, ...]` — 3 words
per line. On failure: `[0, errorLine, reason]` where errorLine 0 marks an
EOF error (reason 11 = missing sections, 12 = unterminated).
-/
namespace ParserProofs.Runtime.StdlibTemplateFFI

open ParserProofs

@[extern "kswiftk_lean_stdlib_template_read"]
opaque readWord (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_stdlib_template_write"]
opaque writeWord (context : USize) (word : UInt64) : IO Unit

@[export kswiftk_lean_stdlib_template_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let failure : UInt64 := 18446744073709551615
  if inputCount < 1 then
    return failure
  let count := (readWord context 0).toNat
  if inputCount < UInt64.ofNat (1 + 19 * count) then
    return failure
  let mut lines : List STLine := []
  for i in [0:count] do
    let base := 1 + 19 * i
    let cls := (readWord context (UInt64.ofNat base)).toNat
    let typeCount := (readWord context (UInt64.ofNat (base + 1))).toNat
    let mut types : Array Nat := #[]
    for j in [0:16] do
      if j < typeCount then
        types := types.push (readWord context (UInt64.ofNat (base + 2 + j))).toNat
    let flags := (readWord context (UInt64.ofNat (base + 18))).toNat
    lines := ⟨cls, typeCount, types, flags⟩ :: lines
  match stScan lines.reverse with
  | .inl plan =>
    writeWord context 1
    for i in [0:plan.roles.length] do
      writeWord context (UInt64.ofNat (plan.roles[i]!))
      let (m, k) := plan.conds[i]!
      writeWord context (UInt64.ofNat m)
      writeWord context (UInt64.ofNat k)
    return UInt64.ofNat (1 + 3 * plan.roles.length)
  | .inr e =>
    writeWord context 0
    match e with
    | .eofMissingSections =>
      writeWord context 0
      writeWord context 11
    | .eofUnterminated =>
      writeWord context 0
      writeWord context 12
    | .at line reason =>
      writeWord context (UInt64.ofNat line)
      writeWord context (UInt64.ofNat reason)
    return 3

end ParserProofs.Runtime.StdlibTemplateFFI
