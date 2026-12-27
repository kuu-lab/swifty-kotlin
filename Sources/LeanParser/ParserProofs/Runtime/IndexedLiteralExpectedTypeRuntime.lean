import ParserProofs.TypeInference

/-
Record-shaped contextual integer literal adaptation for the generated word binding.
-/
namespace ParserProofs.Runtime.ContextualIndexLiteral

open ParserProofs.IndexedLiteralExpectedType

structure ContextualInput where
  rows : Array UInt64
  parameterIndex : UInt64
  isLiteral : Bool

structure ContextualResult where
  expected : Option PrimitiveKind

private def decodeRow (row : UInt64) : CandidateFacts :=
  { hasSignature := ((row >>> 8) &&& 1) == 1
    paramCount := (row >>> 16).toNat
    primitive := PrimitiveKind.ofTag (row &&& 0xff).toNat }

-- @describe word ParserProofs.Runtime.ContextualIndexLiteral.run
def run (input : ContextualInput) : ContextualResult :=
  let candidates := input.rows.toList.map decodeRow
  ⟨contextualExpectedType input.isLiteral input.parameterIndex.toNat candidates⟩

end ParserProofs.Runtime.ContextualIndexLiteral

namespace ParserProofs.Runtime.UncheckedArrayViewLiteral

open ParserProofs.IndexedLiteralExpectedType

structure ViewInput where
  valueIsLiteral : Bool
  receiverIsUnsafeCast : Bool
  castOperandHasType : Bool
  sourceIsKotlinArray : Bool
  sourcePrimitive : Option PrimitiveKind
  viewIsKotlinArray : Bool
  viewElementIsNonNullAny : Bool

structure ViewResult where
  expected : Option PrimitiveKind

-- @describe scalar ParserProofs.Runtime.UncheckedArrayViewLiteral.run
def run (input : ViewInput) : ViewResult :=
  ⟨uncheckedViewExpectedType {
    valueIsLiteral := input.valueIsLiteral
    receiverIsUnsafeCast := input.receiverIsUnsafeCast
    castOperandHasType := input.castOperandHasType
    sourceIsKotlinArray := input.sourceIsKotlinArray
    sourcePrimitive := input.sourcePrimitive
    viewIsKotlinArray := input.viewIsKotlinArray
    viewElementIsNonNullAny := input.viewElementIsNonNullAny
  }⟩

end ParserProofs.Runtime.UncheckedArrayViewLiteral
