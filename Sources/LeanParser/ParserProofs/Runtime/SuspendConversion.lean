/-
Record-shaped suspend conversion decision for the generated scalar binding.
-/
import ParserProofs.SuspendConversion

namespace ParserProofs.Runtime.SuspendConversion

structure ConversionScalarInput where
  targetIsSuspendFunction : UInt8
  kind : UInt8
  isSuspend : UInt8
  nonNull : UInt8

structure ConversionScalarResult where
  tag : UInt8

private def decodeSource (kind isSuspend nonNull : UInt8) : ParserProofs.ConversionSource :=
  match kind.toNat with
  | 0 => .functionType (isSuspend != 0) (nonNull != 0)
  | 1 => .classDirectFunction (nonNull != 0)
  | 2 => .classInheritedOnly
  | 3 => .classNoFunction
  | _ => .other

-- @describe scalar
def run (input : ConversionScalarInput) : ConversionScalarResult :=
  match ParserProofs.conversionDecision
      (input.targetIsSuspendFunction != 0) (decodeSource input.kind input.isSuspend input.nonNull) with
  | .reject => ⟨0⟩
  | .useDirect => ⟨1⟩
  | .useInherited => ⟨2⟩

end ParserProofs.Runtime.SuspendConversion
