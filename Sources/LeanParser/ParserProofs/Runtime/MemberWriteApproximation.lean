import ParserProofs.MemberWriteApproximation

namespace ParserProofs.Runtime.MemberWriteApproximation

open ParserProofs.MemberWriteApproximation

structure Input where
  operation : UInt8
  bound : UInt8
  first : UInt8
  second : UInt8

structure Result where
  action : UInt8

private def decodeVariance : UInt8 → ParserProofs.CaptureVariance
  | 1 => .out
  | 2 => .input
  | _ => .invariant

private def decodeProjection : UInt8 → Projection
  | 1 => .out
  | 2 => .input
  | 3 => .star
  | _ => .invariant

private def encodeBound : Option Bound → UInt8
  | some .lower => 0
  | some .upper => 1
  | none => 2

private def encodeSource : BoundSource → UInt8
  | .argument => 0
  | .declared => 1
  | .nothing => 2

private def encodeArgument (bound : Bound) (declaration : ParserProofs.CaptureVariance)
    (projection : Projection) : UInt8 :=
  match projection with
  | .star => 3
  | _ => encodeBound (argumentPlan bound declaration projection)

private def encodeInvariant : InvariantResult → UInt8
  | .exact => 0
  | .out => 1
  | .input => 2
  | .nothing => 3
  | .nullableAny => 4

-- @describe scalar
def run (input : Input) : Result :=
  let bound : Bound := if input.bound == 0 then .lower else .upper
  ⟨match input.operation with
  | 0 =>
    let pair := receiverBounds (decodeProjection input.first)
    encodeSource pair.1 ||| (encodeSource pair.2 <<< 2)
  | 1 => encodeBound (nestedBound bound .input)
  | 2 => encodeArgument bound (decodeVariance input.second) (decodeProjection input.first)
  | 3 => encodeInvariant (resolveInvariant bound (input.first == 0) (input.first == 1) (input.second != 0))
  | 4 => match resolveCycle bound with
    | .nothing => 0
    | .nullableAny => 1
  | _ => 255⟩

end ParserProofs.Runtime.MemberWriteApproximation
