import ParserProofs.FlowArgumentToCollect

namespace ParserProofs.Runtime.FlowBuilderElement
open ParserProofs.FlowBuilderInference

structure ElementInput where
  hasPreferred : UInt8
  preferredType : UInt32
  projectionKind : UInt8
  projectedType : UInt32
  hasEmissions : UInt8

structure ElementResult where
  tag : UInt8
  type : UInt32

private def decodeProjection (kind : UInt8) (type : UInt32) : Option Projection :=
  match kind with
  | 1 => some (.invariant type)
  | 2 => some (.contravariant type)
  | 3 => some (.covariant type)
  | 4 => some .star
  | _ => none

-- @describe scalar
def run (input : ElementInput) : ElementResult :=
  let preferred := if input.hasPreferred != 0 then some input.preferredType else none
  match selectElement preferred (decodeProjection input.projectionKind input.projectedType)
      (input.hasEmissions != 0) with
  | .noEvidence => ⟨0, 0⟩
  | .fixed type => ⟨1, type⟩
  | .joinEmissions => ⟨2, 0⟩

end ParserProofs.Runtime.FlowBuilderElement
