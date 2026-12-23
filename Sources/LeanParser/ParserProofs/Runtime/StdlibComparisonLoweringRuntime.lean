import ParserProofs.StdlibComparisonLowering

namespace ParserProofs.Runtime.StdlibComparisonCall

open ParserProofs.StdlibComparisonCall

structure Input where
  shadowed : Bool
  hasStdlibCandidate : Bool
  hasOtherTopLevelCandidate : Bool
  operation : Option Operation
  numericType : Option NumericType
  arity : UInt64

structure Result where
  kind : Option Kind

-- @describe scalar ParserProofs.Runtime.StdlibComparisonCall.run
def run (input : Input) : Result :=
  ⟨classify input.shadowed input.hasStdlibCandidate input.hasOtherTopLevelCandidate
    input.operation input.numericType input.arity.toNat⟩

end ParserProofs.Runtime.StdlibComparisonCall

namespace ParserProofs.Runtime.StdlibComparisonPlan

open ParserProofs.StdlibComparisonPlan

structure Input where
  fixedKind : UInt8
  arity : UInt64
  extremum : UInt8
  firstPrimitive : UInt8
  allNumeric : UInt8
  hasComparator : UInt8
  hasComparableBound : UInt8
  hasTypeParameters : UInt8
  isVararg : UInt8

structure Result where
  strategy : UInt8
  predicate : UInt8
  foldFromRight : UInt8

private def decodeFixedKind : UInt8 → Option (Extremum × Primitive × Nat)
  | 1 | 2 => some (.maximum, .integer, 2)
  | 3 => some (.maximum, .double, 2)
  | 4 => some (.maximum, .float, 2)
  | 5 | 6 => some (.maximum, .integer, 3)
  | 7 => some (.maximum, .double, 3)
  | 8 => some (.maximum, .float, 3)
  | 9 | 10 | 13 | 14 => some (.minimum, .integer, 2)
  | 11 => some (.minimum, .double, 2)
  | 12 => some (.minimum, .float, 2)
  | 15 | 16 | 19 | 20 => some (.minimum, .integer, 3)
  | 17 => some (.minimum, .double, 3)
  | 18 => some (.minimum, .float, 3)
  | _ => none

private def decodeExtremum : UInt8 → Option Extremum
  | 1 => some .maximum
  | 2 => some .minimum
  | _ => none

private def decodePrimitive : UInt8 → Primitive
  | 1 => .float
  | 2 => .double
  | _ => .integer

private def encodeStrategy : Strategy → UInt8
  | .primitive => 1
  | .floatingPoint .minimum .float => 2
  | .floatingPoint .maximum .float => 3
  | .floatingPoint .minimum .double => 4
  | .floatingPoint .maximum .double => 5
  | .comparable => 6
  | .comparator => 7
  | .floatingPoint _ .integer => 0

private def plan (input : Input) : Option Plan := do
  if input.fixedKind != 0 then
    let (extremum, primitive, expectedArity) ← decodeFixedKind input.fixedKind
    fixedPlan extremum primitive expectedArity input.arity.toNat
  else
    let extremum ← decodeExtremum input.extremum
    signaturePlan extremum input.arity.toNat {
      firstPrimitive := decodePrimitive input.firstPrimitive
      allNumeric := input.allNumeric != 0
      hasComparator := input.hasComparator != 0
      hasComparableBound := input.hasComparableBound != 0
      hasTypeParameters := input.hasTypeParameters != 0
      isVararg := input.isVararg != 0
    }

-- @describe scalar ParserProofs.Runtime.StdlibComparisonPlan.run
def run (input : Input) : Result :=
  match plan input with
  | none => ⟨0, 0, 0⟩
  | some selected =>
    let predicate := match selected.selectIf with
      | .lessThan => 1
      | .greaterThan => 2
    ⟨encodeStrategy selected.strategy, predicate, if selected.foldFromRight then 1 else 0⟩

end ParserProofs.Runtime.StdlibComparisonPlan
