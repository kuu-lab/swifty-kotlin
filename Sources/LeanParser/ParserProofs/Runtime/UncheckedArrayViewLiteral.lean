import ParserProofs.TypeInference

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

-- @describe scalar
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
