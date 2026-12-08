import ParserProofs.RangeSourceMemberResolution

namespace ParserProofs.Runtime.RangeSourceMemberResolution

open ParserProofs.RangeSourceMemberResolution

structure ResolutionInput where
  hasClassType : Bool
  nominalKind : UInt8
  isRangeExpr : Bool
  allowSyntacticRangeExpression : Bool
  isFloatingPointRangeExpr : Bool
  isCharRangeExpr : Bool
  isULongRangeExpr : Bool
  isUIntRangeExpr : Bool
  primitiveType : UInt8
  isDownTo : Bool

structure ResolutionResult where
  markerKind : UInt8
  receiverKind : UInt8
  lookupTypeKind : UInt8

private def encodeOptional : Option ReceiverKind → UInt8
  | some kind => encodeReceiverKind kind
  | none => 0

-- @describe word
def run (input : ResolutionInput) : ResolutionResult :=
  let marker := markerKind
    input.hasClassType
    (decodeReceiverKind input.nominalKind)
    input.isRangeExpr
    input.allowSyntacticRangeExpression
    input.isFloatingPointRangeExpr
    input.isCharRangeExpr
    input.isULongRangeExpr
    input.isUIntRangeExpr
    (decodePrimitiveType input.primitiveType)
  let receiver := memberCallReceiverKind marker input.isDownTo
  ⟨encodeOptional marker, encodeOptional receiver, encodeOptional (lookupTypeKind receiver)⟩

end ParserProofs.Runtime.RangeSourceMemberResolution
