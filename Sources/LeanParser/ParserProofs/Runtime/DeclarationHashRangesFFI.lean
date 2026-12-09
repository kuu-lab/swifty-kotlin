import Init.Data.SInt.Basic
import ParserProofs.DeclarationHashRanges

namespace ParserProofs.Runtime.DeclarationHashRangesFFI

open ParserProofs.DeclarationHashRanges

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

/- One source length followed by nine words per declaration: signed declaration and body
   endpoints, then has-body, expression-body, script-entry, inline and explicit-return-type flags.
   Outputs four pairs of byte offsets and the append-body flag for each declaration. -/
@[export kswiftk_lean_declaration_hash_ranges_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  if total == 0 || (total - 1) % 9 != 0 then
    throw (IO.userError "Invalid declaration hash range input length")
  let length := (readInput context 0).toNat
  let mut declarations := #[]
  for row in [:(total - 1) / 9] do
    let read (field : Nat) := readInput context (UInt64.ofNat (1 + 9 * row + field))
    let body : Option Body :=
      if read 4 == 0 then none
      else some ⟨(read 2).toInt64.toInt, (read 3).toInt64.toInt, read 5 != 0⟩
    declarations := declarations.push {
      start := (read 0).toInt64.toInt
      stop := (read 1).toInt64.toInt
      body
      isScriptEntryPoint := read 6 != 0
      isInline := read 7 != 0
      hasReturnType := read 8 != 0
    }
  let mut written : UInt64 := 0
  for p in plans length declarations do
    for s in #[p.whole, p.body, p.signaturePrefix, p.signatureSuffix] do
      writeOutput context written (UInt64.ofNat s.start)
      writeOutput context (written + 1) (UInt64.ofNat s.stop)
      written := written + 2
    writeOutput context written (if p.appendBodyToSignature then 1 else 0)
    written := written + 1
  return written

end ParserProofs.Runtime.DeclarationHashRangesFFI
