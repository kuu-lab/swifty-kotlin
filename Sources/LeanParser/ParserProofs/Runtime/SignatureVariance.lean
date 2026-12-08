import ParserProofs.SignatureVariancePrefix

namespace ParserProofs.Runtime.SignatureVariance

structure SignatureVarianceInput where
  kind : UInt8
  declVariance : UInt8
  parameterPosition : UInt8
  suppressed : UInt8
  argumentFinal : UInt8
  forcedWildcard : UInt8

structure SignatureVarianceResult where
  tag : UInt8

private def decodeKind (cell : UInt8) : ParserProofs.ArgKind :=
  match cell.toNat with
  | 0 => .invariant
  | 1 => .inKind
  | 2 => .outKind
  | _ => .star

private def decodeVariance (cell : UInt8) : ParserProofs.Variance :=
  match cell.toNat with
  | 0 => .vInvariant
  | 1 => .vIn
  | _ => .vOut

private def encodeTag : ParserProofs.SigPrefix → UInt8
  | .plus => 0
  | .minus => 1
  | .starPrefix => 2
  | .empty => 3

-- @describe scalar
def run (input : SignatureVarianceInput) : SignatureVarianceResult :=
  ⟨encodeTag (ParserProofs.variancePrefix
    (decodeKind input.kind)
    (decodeVariance input.declVariance)
    (input.parameterPosition != 0)
    (input.suppressed != 0)
    (input.argumentFinal != 0)
    (input.forcedWildcard != 0))⟩

end ParserProofs.Runtime.SignatureVariance
