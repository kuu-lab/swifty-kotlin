import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.SuspendConversion

structure ConversionScalarInput where
  targetIsSuspendFunction : Bool
  kind : UInt8
  isSuspend : Bool
  nonNull : Bool

structure ConversionScalarResult where
  decision : ParserProofs.ConversionDecision

private def decodeSource (kind : UInt8) (isSuspend nonNull : Bool) : ParserProofs.ConversionSource :=
  match kind.toNat with
  | 0 => .functionType isSuspend nonNull
  | 1 => .classDirectFunction nonNull
  | 2 => .classInheritedOnly
  | 3 => .classNoFunction
  | _ => .other

-- @describe scalar
def run (input : ConversionScalarInput) : ConversionScalarResult :=
  ⟨ParserProofs.conversionDecision
    input.targetIsSuspendFunction (decodeSource input.kind input.isSuspend input.nonNull)⟩

end ParserProofs.Runtime.SuspendConversion
