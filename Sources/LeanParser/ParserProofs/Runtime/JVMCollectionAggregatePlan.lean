/-
Typed JVM collection aggregate planning exposed through the generated scalar binding.
-/
import ParserProofs.JVMCollectionAggregatePlan

namespace ParserProofs.Runtime.JVMCollectionAggregatePlan

open ParserProofs.JVMAggregateNumeric
open ParserProofs.JVMCollectionAggregatePlan

structure Input where
  operation : UInt8
  typeOwner : UInt8
  expressionOwner : UInt8
  argumentCount : UInt8
  firstArgumentIsSpread : UInt8
  isExtension : UInt8
  projection : UInt8
  elementType : UInt8
  elementNullability : UInt8
  primitiveNullability : UInt8
  callbackShape : UInt8

structure Result where
  selection : UInt8
  elementType : UInt8
  accumulatorType : UInt8
  usesCounter : UInt8
  emptyAverageIsNaN : UInt8
  rejection : UInt8
  callbackRejected : UInt8

def decodeOperation : UInt8 → Operation
  | 1 => .sum
  | 2 => .average
  | 3 => .runningReduce
  | _ => .unknown

def decodeOwner : UInt8 → Owner
  | 1 => .iterable
  | 2 => .collection
  | 3 => .list
  | 4 => .set
  | 5 => .arrayList
  | 6 => .intRange
  | 7 => .intProgression
  | 8 => .other
  | _ => .unavailable

def decodeProjection : UInt8 → Projection
  | 1 => .invariant
  | 2 => .out
  | 3 => .input
  | 4 => .star
  | _ => .unavailable

def decodeElement : UInt8 → Option Element
  | 1 => some .byte
  | 2 => some .short
  | 3 => some .int
  | 4 => some .long
  | 5 => some .float
  | 6 => some .double
  | 7 => some .ubyte
  | 8 => some .ushort
  | 9 => some .uint
  | 10 => some .ulong
  | 11 => some .char
  | 12 => some .boolean
  | _ => none

def decodeNullability : UInt8 → Nullability
  | 1 => .nonNull
  | 2 => .nullable
  | 3 => .platform
  | _ => .unknown

def decodeCallbackShape : UInt8 → CallbackShape
  | 1 => .binary
  | 2 => .otherArity
  | 3 => .notFunction
  | _ => .unavailable

def encodeSelection : Selection → UInt8
  | .none => 0
  | .runningReduce => 1
  | .numericAggregate => 2

def encodeElement : Option Element → UInt8
  | some .byte => 1
  | some .short => 2
  | some .int => 3
  | some .long => 4
  | some .float => 5
  | some .double => 6
  | some .ubyte => 7
  | some .ushort => 8
  | some .uint => 9
  | some .ulong => 10
  | some .char => 11
  | some .boolean => 12
  | none => 0

def encodeNumericType : Option NumericType → UInt8
  | some .int => 1
  | some .long => 2
  | some .float => 3
  | some .double => 4
  | some .uint => 5
  | some .ulong => 6
  | none => 0

def encodeRejection : Rejection → UInt8
  | .none => 0
  | .unsupportedOperation => 1
  | .invalidArgumentCount => 2
  | .spreadArgument => 3
  | .unsupportedOwner => 4
  | .extensionCall => 5
  | .missingElementType => 6
  | .rejectedProjection => 7
  | .nullableElement => 8
  | .nonPrimitiveElement => 9
  | .unsupportedElementType => 10

def encodeBool (value : Bool) : UInt8 :=
  if value then 1 else 0

-- @describe scalar
def run (input : Input) : Result :=
  let typed : ParserProofs.JVMCollectionAggregatePlan.Input := {
    operation := decodeOperation input.operation
    typeOwner := decodeOwner input.typeOwner
    expressionOwner := decodeOwner input.expressionOwner
    argumentCount := input.argumentCount.toNat
    firstArgumentIsSpread := input.firstArgumentIsSpread != 0
    isExtension := input.isExtension != 0
    projection := decodeProjection input.projection
    elementType := decodeElement input.elementType
    elementNullability := decodeNullability input.elementNullability
    primitiveNullability := decodeNullability input.primitiveNullability
    callbackShape := decodeCallbackShape input.callbackShape
  }
  let result := ParserProofs.JVMCollectionAggregatePlan.plan typed
  {
    selection := encodeSelection result.selection
    elementType := encodeElement result.elementType
    accumulatorType := encodeNumericType result.accumulatorType
    usesCounter := encodeBool result.usesCounter
    emptyAverageIsNaN := encodeBool result.emptyAverageIsNaN
    rejection := encodeRejection result.rejection
    callbackRejected := encodeBool result.callbackRejected
  }

end ParserProofs.Runtime.JVMCollectionAggregatePlan
