import ParserProofs.JVMMemberInteropPlans

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
/-
Record-shaped routing and ABI plan for JVM property delegate calls.
-/

namespace ParserProofs.Runtime.JVMDelegateCallRouting

structure Input where
  propertyInterface : UInt64
  operation : UInt64
  mapAccessorsFacade : Bool
  argumentCount : UInt64
  foreignAvailable : Bool
  foreignExtension : Bool
  foreignParameterCount : UInt64
  foreignResultIsUnit : Bool
  referenceAvailable : Bool
  referenceParameterCount : UInt64
  referenceResultIsUnit : Bool

structure Result where
  route : ParserProofs.JVMDelegateCallRoute
  prependDelegate : Bool
  exactArity : Bool
  abiArgumentCount : UInt64
  result : ParserProofs.JVMDelegateCallResult

-- @describe word ParserProofs.Runtime.JVMDelegateCallRouting.run
def run (input : Input) : Result :=
  let plan := ParserProofs.jvmDelegateCallPlan {
    propertyInterface := input.propertyInterface.toNat
    operation := input.operation.toNat
    mapAccessorsFacade := input.mapAccessorsFacade
    argumentCount := input.argumentCount.toNat
    foreignAvailable := input.foreignAvailable
    foreignExtension := input.foreignExtension
    foreignParameterCount := input.foreignParameterCount.toNat
    foreignResultIsUnit := input.foreignResultIsUnit
    referenceAvailable := input.referenceAvailable
    referenceParameterCount := input.referenceParameterCount.toNat
    referenceResultIsUnit := input.referenceResultIsUnit
  }
  ⟨plan.route, plan.prependDelegate, plan.exactArity, UInt64.ofNat plan.abiArgumentCount, plan.result⟩

end ParserProofs.Runtime.JVMDelegateCallRouting
end

section

/- Original module: JavaCollectionsFlexToWarning. -/


section
namespace ParserProofs.Runtime.JavaCollectionsFlex

structure DecisionInput where
  nullability : UInt8
  captured : Bool

structure DecisionResult where
  shouldFlex : Bool

-- @describe scalar ParserProofs.Runtime.JavaCollectionsFlex.run
def run (input : DecisionInput) : DecisionResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.shouldFlex input.nullability input.captured⟩

end ParserProofs.Runtime.JavaCollectionsFlex
end

section
namespace ParserProofs.Runtime.JavaCollectionsSignature

structure ScanInput where
  methodAndArguments : ByteArray
  methodLength : UInt64

structure ScanResult where
  isPlatform : Bool

-- @describe word ParserProofs.Runtime.JavaCollectionsSignature.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.isPlatformSignature
    input.methodAndArguments.toList input.methodLength.toNat⟩

end ParserProofs.Runtime.JavaCollectionsSignature
end

section
namespace ParserProofs.Runtime.JavaCollectionsWarning

structure ScanInput where
  arguments : ByteArray
  explicitCount : UInt64
  expectedCount : UInt64

structure ScanResult where
  shouldWarn : Bool

-- @describe word ParserProofs.Runtime.JavaCollectionsWarning.run
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.JavaCollectionsPlatform.shouldWarn
    input.arguments.toList input.explicitCount.toNat input.expectedCount.toNat⟩

end ParserProofs.Runtime.JavaCollectionsWarning
end

end

section

/- Original module: SpecialBuiltinBarrierDefault. -/

namespace ParserProofs.Runtime.SpecialBuiltinBarrierDefault

structure ScanInput where
  bytes : ByteArray
  ownerByteCount : Nat
  arity : Nat

structure ScanResult where
  tag : UInt64

-- @describe word ParserProofs.Runtime.SpecialBuiltinBarrierDefault.run
def run (input : ScanInput) : ScanResult := Id.run do
  if input.ownerByteCount > input.bytes.size then
    return ⟨0xffffffffffffffff⟩
  let some owner := String.fromUTF8? (input.bytes.extract 0 input.ownerByteCount)
    | return ⟨0xffffffffffffffff⟩
  let some name := String.fromUTF8? (input.bytes.extract input.ownerByteCount input.bytes.size)
    | return ⟨0xffffffffffffffff⟩
  return ⟨match ParserProofs.SpecialBuiltinBarrierDefault.select owner name input.arity with
    | none => 0
    | some .booleanFalse => 1
    | some .indexNegativeOne => 2
    | some .nullValue => 3⟩

end ParserProofs.Runtime.SpecialBuiltinBarrierDefault

end
