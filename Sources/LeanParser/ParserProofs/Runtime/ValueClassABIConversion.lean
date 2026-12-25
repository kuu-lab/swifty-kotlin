import ParserProofs.ValueClassConversionPlans

namespace ParserProofs.Runtime.ValueClassABIConversion

open ParserProofs.ValueClassABIConversion

structure Input where
  isCopy : Bool
  symbolRepresentation : UInt8
  symbolClass : UInt32
  nameRepresentation : UInt8
  nameClass : UInt32
  targetRepresentation : UInt8
  targetClass : UInt32
  rawRuntimeResult : Bool
  boxedRuntimeResult : Bool

structure Result where
  signatureSource : UInt8
  hasConversion : Bool
  boxing : Bool
  classSymbol : UInt32

private def shape (tag : UInt8) (classSymbol : UInt32) : Shape :=
  ⟨match tag with
    | 0 => .missing
    | 2 => .erased
    | 3 => .nullableClass
    | 4 => .referenceClass
    | 5 => .valueClass
    | 6 => .nullableUnderlying
    | 7 => .referenceBacked
    | _ => .other,
    classSymbol⟩

-- @describe word
def run (input : Input) : Result :=
  let symbol := shape input.symbolRepresentation input.symbolClass
  let target := shape input.targetRepresentation input.targetClass
  let planned :=
    if input.isCopy then (planCopy symbol target).map fun conversion => (.symbol, conversion)
    else
      let name := shape input.nameRepresentation input.nameClass
      planCallResult symbol name target input.rawRuntimeResult input.boxedRuntimeResult
  match planned with
  | none => ⟨0, false, false, 0⟩
  | some (signature, conversion) =>
    let signatureSource := match signature with
      | .symbol => 0
      | .name => 1
      | .runtime => 2
    ⟨signatureSource, true, decide (conversion.direction = .box), conversion.classSymbol⟩

end ParserProofs.Runtime.ValueClassABIConversion
