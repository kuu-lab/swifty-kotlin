import ParserProofs.DefaultMaskLayout

set_option warningAsError true

namespace ParserProofs.Runtime.DefaultMaskLayoutFFI

@[extern "kswiftk_lean_default_mask_layout_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_default_mask_layout_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat != 2 then
    return (18446744073709551615 : UInt64)
  let paramCount := (readInput context 0).toNat
  let layoutCount := (readInput context 1).toNat
  writeOutput context 0 (UInt64.ofNat (ParserProofs.maskWordCount paramCount))
  let mut written : Nat := 1
  for index in List.range layoutCount do
    let bit := ParserProofs.maskBitOf index
    writeOutput context (UInt64.ofNat written) (UInt64.ofNat bit.1)
    writeOutput context (UInt64.ofNat (written + 1)) (UInt64.ofNat bit.2)
    written := written + 2
  return UInt64.ofNat written

@[export kswiftk_lean_default_mask_layout_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.DefaultMaskLayoutFFI
