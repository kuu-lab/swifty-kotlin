/-
Record-shaped Comparable Char compareTo lowering decision for the generated
scalar binding.
-/
import ParserProofs.ComparableCharCompareTo

namespace ParserProofs.Runtime.ComparableCharCompareTo

open ParserProofs.ComparableCharCompareTo

structure CompareToScalarInput where
  singleArgument : UInt8
  compareToName : UInt8
  knownComparableCallee : UInt8
  receiverShape : UInt8
  receiverNonEscaping : UInt8
  safeCall : UInt8
  receiverNullable : UInt8

structure CompareToScalarResult where
  route : UInt8
  unwrapReceiver : UInt8
  nullableResult : UInt8
  deferArgument : UInt8

private def boolOf (tag : UInt8) : Bool := tag != 0

private def boolTag (value : Bool) : UInt8 := if value then 1 else 0

-- @describe scalar
def run (input : CompareToScalarInput) : CompareToScalarResult :=
  let facts : Facts := {
    singleArgument := boolOf input.singleArgument
    compareToName := boolOf input.compareToName
    knownComparableCallee := boolOf input.knownComparableCallee
    receiverShape := receiverShapeFromCode input.receiverShape.toNat
    receiverNonEscaping := boolOf input.receiverNonEscaping
    safeCall := boolOf input.safeCall
    receiverNullable := boolOf input.receiverNullable
  }
  let selectedRoute := route facts
  let routeTag : UInt8 := match selectedRoute with
    | .fallback => 0
    | .directPrimitiveCompare => 1
    | .nullMergedPrimitiveCompare => 2
  {
    route := routeTag
    unwrapReceiver := boolTag (unwrapReceiver facts)
    nullableResult := boolTag (usesNullableResult facts)
    deferArgument := boolTag (defersArgumentEvaluation facts)
  }

end ParserProofs.Runtime.ComparableCharCompareTo
