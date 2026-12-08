/-
Record-shaped unchecked Array view literal adaptation for the generated scalar binding.
-/
import ParserProofs.IndexedLiteralExpectedType

namespace ParserProofs.Runtime.UncheckedArrayViewLiteral

open ParserProofs.IndexedLiteralExpectedType

structure ViewInput where
  valueIsLiteral : UInt8
  receiverIsUnsafeCast : UInt8
  castOperandHasType : UInt8
  sourceIsKotlinArray : UInt8
  sourcePrimitiveTag : UInt8
  viewIsKotlinArray : UInt8
  viewElementIsNonNullAny : UInt8

structure ViewResult where
  expected : UInt8

private def flag (word : UInt8) : Bool := word != 0

-- @describe scalar
def run (input : ViewInput) : ViewResult :=
  let facts : ViewFacts := {
    valueIsLiteral := flag input.valueIsLiteral
    receiverIsUnsafeCast := flag input.receiverIsUnsafeCast
    castOperandHasType := flag input.castOperandHasType
    sourceIsKotlinArray := flag input.sourceIsKotlinArray
    sourcePrimitive := PrimitiveKind.ofTag input.sourcePrimitiveTag.toNat
    viewIsKotlinArray := flag input.viewIsKotlinArray
    viewElementIsNonNullAny := flag input.viewElementIsNonNullAny }
  match uncheckedViewExpectedType facts with
  | some primitive => ⟨(PrimitiveKind.tag primitive).toUInt8⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.UncheckedArrayViewLiteral
