set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section
namespace ParserProofs.ConstMemberFold

inductive Operation where
  | other | indexedGet | plus | length | get | code | toInt | toLong | toFloat | toDouble
  | toChar | compareTo | toString | unaryPlus | unaryMinus | not | inv | and | or | xor
  | shl | shr | ushr | minus | times | div | rem | mod | floorDiv | toByte | toShort
  deriving DecidableEq

inductive ValueType where
  | other | boolean | byte | short | int | long | float | double | char | string
  | ubyte | ushort | uint | ulong
  deriving DecidableEq

inductive SymbolPath where
  | missing | other | kotlin | kotlinText | kotlinString | kotlinComparable
  deriving DecidableEq

inductive ParameterList where
  | unavailable | empty | int | string | other
  deriving DecidableEq

structure CallFacts where
  operation : Operation
  receiver : ValueType
  arity : Nat
  argument : ValueType
  exactArgument : Bool
  spread : Bool
  calleePath : SymbolPath
  sourceBacked : Bool
  synthetic : Bool
  syntheticStub : Bool
  function : Bool
  comparableOwner : Bool
  extensionReceiver : Bool
  declaredReceiver : ValueType
  parameters : ParameterList
  resultType : ValueType
  propertyPath : SymbolPath
  sourceBackedProperty : Bool
  propertyReceiver : ValueType

private def isUnsigned : ValueType → Bool
  | .ubyte | .ushort | .uint | .ulong => true
  | _ => false

private def isFloating : ValueType → Bool
  | .float | .double => true
  | _ => false

private def isSignedInteger : ValueType → Bool
  | .byte | .short | .int | .long => true
  | _ => false

private def isSignedNumeric (type : ValueType) : Bool :=
  isSignedInteger type || isFloating type

private def isNumeric (type : ValueType) : Bool :=
  isSignedNumeric type || type == .char || isUnsigned type

private def isPrimitive (type : ValueType) : Bool :=
  isNumeric type || type == .boolean

private def supportsComparison (receiver argument : ValueType) : Bool :=
  (isSignedNumeric receiver && isSignedNumeric argument) ||
    (receiver == argument && (isPrimitive receiver || receiver == .string))

private def sourceExtension (call : CallFacts) : Bool :=
  call.sourceBacked && !call.synthetic && call.extensionReceiver

private def kotlinExtension (call : CallFacts) : Bool :=
  call.sourceBacked && call.calleePath == .kotlin && call.declaredReceiver == call.receiver

private def kotlinNumericConversion (call : CallFacts) (result : ValueType) : Bool :=
  call.function && call.calleePath == .kotlin && call.declaredReceiver == call.receiver &&
    call.parameters == .empty && call.resultType == result &&
    (call.sourceBacked || call.syntheticStub)

private def kotlinExtensionProperty (call : CallFacts) (receiver : ValueType) : Bool :=
  call.propertyPath == .kotlin && call.sourceBackedProperty && call.propertyReceiver == receiver

private def kotlinTextFunction (call : CallFacts) (parameter : ParameterList)
    (result : ValueType) : Bool :=
  call.function && call.calleePath == .kotlinText && call.sourceBacked &&
    call.declaredReceiver == .string && call.parameters == parameter && call.resultType == result

private def kotlinComparableMember (call : CallFacts) : Bool :=
  call.function && call.sourceBacked && call.calleePath == .kotlinComparable &&
    call.comparableOwner

private def floatingConversion (call : CallFacts) (result : ValueType) : Bool :=
  call.arity == 0 &&
    (isFloating call.receiver || (result == .float || result == .double) &&
      (isSignedInteger call.receiver || call.receiver == .char)) &&
    (!sourceExtension call || kotlinNumericConversion call result)

def canFold (call : CallFacts) : Bool :=
  let receiver := call.receiver
  let argument := call.argument
  let zero := call.arity == 0
  let one := call.arity == 1
  let intOrLong := receiver == .int || receiver == .long
  let source := sourceExtension call
  let arithmetic := one && !source && isNumeric receiver && isNumeric argument
  if isUnsigned receiver then false else
    match call.operation with
    | .other => false
    | .indexedGet =>
      one && receiver == .string && argument == .int && kotlinTextFunction call .int .char
    | .plus =>
      if receiver == .string then
        one && (call.calleePath == .missing || call.calleePath == .kotlinString ||
          call.calleePath == .kotlinText)
      else arithmetic
    | .length => zero && receiver == .string && kotlinExtensionProperty call .string
    | .get =>
      one && receiver == .string && argument == .int && call.exactArgument &&
        !call.spread && kotlinTextFunction call .int .char
    | .code => zero && receiver == .char && (!source || kotlinExtensionProperty call .char)
    | .toInt =>
      if isFloating receiver then floatingConversion call .int
      else zero && isNumeric receiver && (!source || kotlinNumericConversion call .int)
    | .toLong =>
      if isFloating receiver then floatingConversion call .long
      else zero && isNumeric receiver && (!source || kotlinNumericConversion call .long)
    | .toFloat => floatingConversion call .float
    | .toDouble => floatingConversion call .double
    | .toChar =>
      zero && isNumeric receiver &&
        (!source || receiver == .int && kotlinNumericConversion call .char)
    | .compareTo =>
      one && supportsComparison receiver argument &&
        (!source || kotlinComparableMember call || kotlinExtension call ||
          kotlinTextFunction call .string .int)
    | .toString => zero && !source && (isPrimitive receiver || receiver == .string)
    | .unaryPlus | .unaryMinus => zero && isSignedNumeric receiver && kotlinExtension call
    | .not => zero && !source && receiver == .boolean
    | .inv => zero && !source && intOrLong
    | .and | .or | .xor =>
      one && !source && (receiver == .boolean || intOrLong) && receiver == argument
    | .shl | .shr | .ushr => one && !source && intOrLong && argument == .int
    | .minus | .times | .div | .rem => arithmetic
    | .mod | .floorDiv =>
      let integral := isSignedInteger receiver && isSignedInteger argument
      let floatingMod := call.operation == .mod && isFloating receiver && isFloating argument
      if (integral || floatingMod) && call.sourceBacked then
        one && call.exactArgument && !call.spread && call.function &&
          call.extensionReceiver && kotlinExtension call
      else arithmetic
    | .toByte => zero && isNumeric receiver && (!source || kotlinNumericConversion call .byte)
    | .toShort => zero && isNumeric receiver && (!source || kotlinNumericConversion call .short)

theorem unsignedReceiverRejected (call : CallFacts)
    (h : isUnsigned call.receiver = true) : canFold call = false := by
  simp [canFold, h]

theorem sourceArithmeticRejected (call : CallFacts)
    (operation : call.operation = .times)
    (source : sourceExtension call = true) : canFold call = false := by
  simp [canFold, operation, source]

theorem explicitGetRequiresExactArgument (call : CallFacts)
    (operation : call.operation = .get)
    (exactArgument : call.exactArgument = false) : canFold call = false := by
  simp [canFold, operation, exactArgument]

end ParserProofs.ConstMemberFold
end

section
namespace ParserProofs.ConstPropertyValidation

inductive AnnotationKind where
  | inferred
  | primitive
  | string
  | other
  deriving DecidableEq

def invalidType (annotation : AnnotationKind) (isNonNull : Bool) : Bool :=
  match annotation with
  | .inferred => false
  | .primitive | .string => !isNonNull
  | .other => true

structure HeaderDiagnostics where
  mutableProperty : Bool
  customGetter : Bool
  missingInitializer : Bool
  invalidType : Bool

def headerDiagnostics (isVar hasGetter hasInitializer : Bool)
    (annotation : AnnotationKind) (isNonNull : Bool) : HeaderDiagnostics :=
  ⟨isVar, hasGetter, !hasGetter && !hasInitializer, invalidType annotation isNonNull⟩

theorem getter_excludes_missing_initializer (isVar hasInitializer : Bool)
    (annotation : AnnotationKind) (isNonNull : Bool) :
    (headerDiagnostics isVar true hasInitializer annotation isNonNull).missingInitializer = false :=
  rfl

theorem invalid_type_iff (annotation : AnnotationKind) (isNonNull : Bool) :
    invalidType annotation isNonNull = true ↔
      annotation = .other ∨
        ((annotation = .primitive ∨ annotation = .string) ∧ isNonNull = false) := by
  cases annotation <;> cases isNonNull <;> decide

inductive OwnerSite where
  | file
  | function
  | object
  | companion
  | otherNominal
  deriving DecidableEq

def invalidPosition (site : OwnerSite) : Bool :=
  match site with
  | .file | .object | .companion => false
  | .function | .otherNominal => true

theorem invalid_position_iff (site : OwnerSite) :
    invalidPosition site = true ↔ site = .function ∨ site = .otherNominal := by
  cases site <;> decide

end ParserProofs.ConstPropertyValidation
end
end

section
namespace ParserProofs.ConstantFloatingPointComparison

inductive Format where
  | binary32
  | binary64

def Format.signMask : Format → UInt64
  | .binary32 => 0x80000000
  | .binary64 => 0x8000000000000000

def Format.infinityMagnitude : Format → UInt64
  | .binary32 => 0x7f800000
  | .binary64 => 0x7ff0000000000000

def magnitude (format : Format) (bits : UInt64) : UInt64 :=
  bits &&& (format.signMask - 1)

def isNaN (format : Format) (bits : UInt64) : Bool :=
  magnitude format bits > format.infinityMagnitude

def orderKey (format : Format) (bits : UInt64) : UInt64 :=
  let sign := format.signMask
  let absBits := magnitude format bits
  if bits &&& sign == 0 then sign + absBits else sign - 1 - absBits

def totalOrder (format : Format) (lhs rhs : UInt64) : Ordering :=
  if isNaN format lhs then
    if isNaN format rhs then .eq else .gt
  else if isNaN format rhs then .lt
  else compare (orderKey format lhs) (orderKey format rhs)

inductive Semantics where
  | ieee754
  | constantEvaluation

def order (semantics : Semantics) (format : Format) (lhs rhs : UInt64) : Option Ordering :=
  match semantics with
  | .constantEvaluation => some (totalOrder format lhs rhs)
  | .ieee754 =>
    if isNaN format lhs || isNaN format rhs then none
    else if magnitude format lhs == 0 && magnitude format rhs == 0 then some .eq
    else some (compare (orderKey format lhs) (orderKey format rhs))

inductive Comparison where
  | equal | notEqual | lessThan | lessOrEqual | greaterThan | greaterOrEqual

def Comparison.matches (op : Comparison) (relation : Option Ordering) : Bool :=
  match op with
  | .equal => relation == some .eq
  | .notEqual => relation != some .eq
  | .lessThan => relation == some .lt
  | .lessOrEqual => relation == some .lt || relation == some .eq
  | .greaterThan => relation == some .gt
  | .greaterOrEqual => relation == some .gt || relation == some .eq

end ParserProofs.ConstantFloatingPointComparison
end
