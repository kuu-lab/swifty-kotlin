import ParserProofs.FloatingPointRangeContains

namespace ParserProofs.Runtime.FloatingPointRangeContains

open ParserProofs.FloatingPointRangeContains

structure ContainsInput where
  hasElementType : Bool
  elementType : UInt64
  valueType : UInt64
  floatType : UInt64
  doubleType : UInt64
  rangeOperator : UInt8

structure ContainsResult where
  plan : UInt8

-- @describe word
def run (input : ContainsInput) : ContainsResult :=
  ⟨encodePlan (plan {
    hasElementType := input.hasElementType
    elementType := input.elementType
    valueType := input.valueType
    floatType := input.floatType
    doubleType := input.doubleType
    rangeOperator := input.rangeOperator
  })⟩

end ParserProofs.Runtime.FloatingPointRangeContains
