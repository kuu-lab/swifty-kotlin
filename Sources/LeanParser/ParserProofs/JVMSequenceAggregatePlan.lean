namespace ParserProofs.JVMSequenceAggregatePlan

/- Element tags follow JVMSequenceAggregateElementKind; result tags follow
JVMSequenceAggregateNumericType in the Swift adapter. -/
structure Plan where
  resultType : UInt8
  accumulatorType : UInt8
  usesCounter : Bool
  emptyAverageIsNaN : Bool
  deriving DecidableEq, Repr

def sumResultType (elementType : UInt8) : Option UInt8 :=
  match elementType with
  | 1 | 2 | 3 => some 1
  | 4 => some 2
  | 5 => some 3
  | 6 => some 4
  | 7 | 8 | 9 => some 5
  | 10 => some 6
  | _ => none

def plan (operation projection elementType : UInt8) : Option Plan :=
  if projection != 1 then none
  else match operation with
  | 1 => do
      let resultType ← sumResultType elementType
      return {
        resultType := resultType
        accumulatorType := resultType
        usesCounter := false
        emptyAverageIsNaN := false
      }
  | 2 =>
      if elementType >= 1 && elementType <= 6 then
        some {
          resultType := 4
          accumulatorType := 4
          usesCounter := true
          emptyAverageIsNaN := true
        }
      else none
  | _ => none

end ParserProofs.JVMSequenceAggregatePlan
