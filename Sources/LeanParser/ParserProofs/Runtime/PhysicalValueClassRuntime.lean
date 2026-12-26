import BackendProofs.PhysicalValueClassPlans

set_option warningAsError true

section

/- Original module: JVMValueClassConversion. -/

namespace ParserProofs.Runtime.JVMValueClassConversion

structure Input where
  sameType : UInt8
  sourceHasCarrier : UInt8
  targetHasCarrier : UInt8
  sourceNullable : UInt8
  targetNullable : UInt8

structure Result where
  code : UInt8

-- @describe scalar ParserProofs.Runtime.JVMValueClassConversion.run
def run (input : Input) : Result :=
  let decision := ParserProofs.JVMValueClassConversion.plan
    (input.sameType != 0) (input.sourceHasCarrier != 0) (input.targetHasCarrier != 0)
    (input.sourceNullable != 0) (input.targetNullable != 0)
  ⟨match decision with
   | .identity => 0
   | .box false => 1
   | .box true => 2
   | .unbox false => 3
   | .unbox true => 4
   | .ordinary => 5⟩

end ParserProofs.Runtime.JVMValueClassConversion

end

section

/- Original module: NativeNullableLoweringRuntime. -/

namespace ParserProofs.Runtime.NativeElvis

structure Input where
  lhsAggregate : UInt8
  rhsAggregate : UInt8
  resultAggregate : UInt8

structure Result where
  lhsConversion : UInt8
  rhsConversion : UInt8
  selectAggregate : UInt8
  deriving DecidableEq

private def conversion : PhysicalRepr → PhysicalRepr → UInt8
  | .int64Scalar, .stringStructAggregate => 1
  | .stringStructAggregate, .int64Scalar => 2
  | _, _ => 0

/-- The normalized operands and the null check use the select's physical representation. -/
-- @describe scalar ParserProofs.Runtime.NativeElvis.run
def run (input : Input) : Result :=
  let result := physicalRepr (input.resultAggregate != 0)
  ⟨conversion (physicalRepr (input.lhsAggregate != 0)) result,
   conversion (physicalRepr (input.rhsAggregate != 0)) result,
   UInt8.ofNat (encodeRepr result).toNat⟩

end ParserProofs.Runtime.NativeElvis

namespace ParserProofs.Runtime.NativeNullableZero

inductive Shape where
  | primitive
  | nullablePrimitive
  | platformPrimitive
  | nominal
  | unit
  | nullableUnit
  | platformUnit
  | other

structure Input where
  shape : Shape
  isEnum : Bool
  isCharset : Bool

structure Result where
  preservesZero : Bool

/-- A jump-if-non-null compares only against the sentinel for raw scalar
    representations. Zero is additionally null for reference-like values. -/
-- @describe scalar ParserProofs.Runtime.NativeNullableZero.run
def run (input : Input) : Result :=
  ⟨match input.shape with
   | .nullablePrimitive | .platformPrimitive | .unit | .nullableUnit | .platformUnit => true
   | .nominal => input.isEnum || input.isCharset
   | .primitive | .other => false⟩

theorem nominalZero (isEnum isCharset : Bool) :
    (run ⟨.nominal, isEnum, isCharset⟩).preservesZero = (isEnum || isCharset) := rfl

theorem referenceNull (isEnum isCharset : Bool) :
    (run ⟨.other, isEnum, isCharset⟩).preservesZero = false := rfl

end ParserProofs.Runtime.NativeNullableZero

end

section

/- Original module: ValueClassABIConversion. -/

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

-- @describe word ParserProofs.Runtime.ValueClassABIConversion.run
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

end
