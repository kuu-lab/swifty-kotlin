/-
Record-shaped signature variance prefix for the generated word binding.
-/
import ParserProofs.SignatureVariancePrefix

namespace ParserProofs.Runtime.SignatureVariancePrefix

structure Input where
  kind : UInt64
  declVariance : UInt64
  parameterPosition : UInt64
  suppressed : UInt64

structure Result where
  code : UInt64

private def decodeKind (cell : UInt64) : ParserProofs.ArgKind :=
  match cell with
  | 0 => .invariant
  | 1 => .inKind
  | 2 => .outKind
  | _ => .star

private def decodeVariance (cell : UInt64) : ParserProofs.Variance :=
  match cell with
  | 0 => .vInvariant
  | 1 => .vIn
  | _ => .vOut

def run (input : Input) : Result :=
  let pfx := ParserProofs.variancePrefix (decodeKind input.kind) (decodeVariance input.declVariance)
    (input.parameterPosition != 0) (input.suppressed != 0)
  let code : UInt64 := match pfx with
    | .plus => 0
    | .minus => 1
    | .starPrefix => 2
    | .empty => 3
  ⟨code⟩

end ParserProofs.Runtime.SignatureVariancePrefix
