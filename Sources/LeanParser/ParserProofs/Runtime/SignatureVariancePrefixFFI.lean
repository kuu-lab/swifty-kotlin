import ParserProofs.SignatureVariancePrefix

set_option warningAsError true

namespace ParserProofs.Runtime.SignatureVariancePrefixFFI

@[extern "kswiftk_lean_signature_variance_prefix_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_signature_variance_prefix_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

def decodeKind (cell : UInt64) : ParserProofs.ArgKind :=
  match cell with
  | 0 => .invariant
  | 1 => .inKind
  | 2 => .outKind
  | _ => .star

def decodeVariance (cell : UInt64) : ParserProofs.Variance :=
  match cell with
  | 0 => .vInvariant
  | 1 => .vIn
  | _ => .vOut

def run (context : USize) (inputCount : UInt64) : IO UInt64 := do
  if inputCount.toNat != 4 then
    return (18446744073709551615 : UInt64)
  let kind := decodeKind (readInput context 0)
  let declVariance := decodeVariance (readInput context 1)
  let parameterPosition := readInput context 2 != 0
  let suppressed := readInput context 3 != 0
  let pfx := ParserProofs.variancePrefix kind declVariance parameterPosition suppressed
  let code : UInt64 := match pfx with
    | .plus => 0
    | .minus => 1
    | .starPrefix => 2
    | .empty => 3
  writeOutput context 0 code
  return 1

@[export kswiftk_lean_signature_variance_prefix_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 :=
  run context inputCount

end ParserProofs.Runtime.SignatureVariancePrefixFFI
