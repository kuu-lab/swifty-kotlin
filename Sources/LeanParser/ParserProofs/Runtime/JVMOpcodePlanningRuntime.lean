
namespace ParserProofs.Runtime.JVMArrayOpcode

inductive ArrayOpcodeCarrier where
  | int | long | float | double | reference | byteOrBoolean | char | short
  deriving DecidableEq

structure Input where
  carrier : ArrayOpcodeCarrier
  store : Bool

structure Result where
  opcode : UInt8

private def loadOpcode : ArrayOpcodeCarrier → UInt8
  | .int => 0x2e
  | .long => 0x2f
  | .float => 0x30
  | .double => 0x31
  | .reference => 0x32
  | .byteOrBoolean => 0x33
  | .char => 0x34
  | .short => 0x35

-- @describe scalar ParserProofs.Runtime.JVMArrayOpcode.run
def run (input : Input) : Result :=
  ⟨loadOpcode input.carrier + if input.store then 0x21 else 0⟩

theorem store_offset (carrier : ArrayOpcodeCarrier) :
    (run ⟨carrier, true⟩).opcode = (run ⟨carrier, false⟩).opcode + 0x21 := by
  simp [run]

end ParserProofs.Runtime.JVMArrayOpcode

namespace ParserProofs.Runtime.JVMBinaryEmission

inductive BinaryOperation where
  | add | subtract | multiply | divide | modulo | equal | notEqual | lessThan
  | lessOrEqual | greaterThan | greaterOrEqual | bitwiseAnd | bitwiseOr | bitwiseXor
  | shl | shr | ushr | other
  deriving BEq, DecidableEq

inductive StackCarrier where
  | int | long | float | double | boolean | other
  deriving BEq, DecidableEq

inductive Emission where
  | opcode | divideUnsigned | remainderUnsigned | referenceEquality | numericComparison | unsupported
  deriving DecidableEq

structure Input where
  operation : BinaryOperation
  carrier : StackCarrier
  unsignedWord : Bool
  unsignedShift : Bool
  referenceLike : Bool

structure Result where
  emission : Emission
  opcode : UInt8
  comparisonPrelude : Option UInt8
  compareUnsigned : Bool
  negateEquality : Bool

private def bitwiseBase (input : Input) : Option UInt8 :=
  match input.operation with
  | .bitwiseAnd => some 0x7e
  | .bitwiseOr => some 0x80
  | .bitwiseXor => some 0x82
  | .shl => some 0x78
  | .shr => some (if input.unsignedShift then 0x7c else 0x7a)
  | .ushr => some 0x7c
  | _ => none

private def arithmeticBase : BinaryOperation → Option UInt8
  | .add => some 0x60
  | .subtract => some 0x64
  | .multiply => some 0x68
  | .divide => some 0x6c
  | .modulo => some 0x70
  | _ => none

private def offset : StackCarrier → UInt8
  | .int => 0
  | .long => 1
  | .float => 2
  | _ => 3

private def comparisonOffset : BinaryOperation → Option UInt8
  | .equal => some 0
  | .notEqual => some 1
  | .lessThan => some 2
  | .greaterOrEqual => some 3
  | .greaterThan => some 4
  | .lessOrEqual => some 5
  | _ => none

private def plan (input : Input) : Result :=
  if input.unsignedWord && input.operation == .divide then ⟨.divideUnsigned, 0, none, false, false⟩
  else if input.unsignedWord && input.operation == .modulo then ⟨.remainderUnsigned, 0, none, false, false⟩
  else if let some base := bitwiseBase input then
    ⟨.opcode, base + (if input.carrier == .long then 1 else 0), none, false, false⟩
  else if let some base := arithmeticBase input.operation then
    ⟨.opcode, base + offset input.carrier, none, false, false⟩
  else if input.referenceLike then ⟨.referenceEquality, 0, none, false, input.operation == .notEqual⟩
  else if let some displacement := comparisonOffset input.operation then
    let integerPair := !input.unsignedWord && (input.carrier == .int || input.carrier == .boolean)
    let less := input.operation == .lessThan || input.operation == .lessOrEqual
    let prelude : Option UInt8 :=
      if integerPair || input.unsignedWord then none
      else match input.carrier with
      | .long => some 0x94
      | .float => some (if less then 0x96 else 0x95)
      | _ => some (if less then 0x98 else 0x97)
    ⟨.numericComparison, (if integerPair then 0x9f else 0x99) + displacement,
      prelude, input.unsignedWord, false⟩
  else ⟨.unsupported, 0, none, false, false⟩

-- @describe scalar ParserProofs.Runtime.JVMBinaryEmission.run
def run (input : Input) : Result := plan input

end ParserProofs.Runtime.JVMBinaryEmission

namespace ParserProofs.Runtime.JVMArrayElement

inductive ArrayElementKind where
  | notArray | unsupported | byte | short | char | int | long | float | double | boolean | nested | object
  deriving DecidableEq

structure Input where
  descriptor : ByteArray

structure Result where
  kind : ArrayElementKind

def classify (descriptor : ByteArray) : ArrayElementKind :=
  if descriptor[0]? != some 0x5b then .notArray
  else if descriptor[1]? == some 0x5b then .nested
  else if descriptor.size == 2 then
    match (descriptor[1]? : Option UInt8) with
    | some 0x42 => .byte
    | some 0x53 => .short
    | some 0x43 => .char
    | some 0x49 => .int
    | some 0x4a => .long
    | some 0x46 => .float
    | some 0x44 => .double
    | some 0x5a => .boolean
    | _ => .unsupported
  else if descriptor[1]? == some 0x4c && descriptor[descriptor.size - 1]? == some 0x3b then .object
  else .unsupported

-- @describe word ParserProofs.Runtime.JVMArrayElement.run
def run (input : Input) : Result := ⟨classify input.descriptor⟩

end ParserProofs.Runtime.JVMArrayElement
