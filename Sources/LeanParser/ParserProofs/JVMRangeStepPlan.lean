set_option warningAsError true

namespace ParserProofs.JVMRangeStepPlan

inductive ReceiverType where
  | other
  | intRange
  | intProgression
  | longRange
  | longProgression
  | charRange
  | charProgression
  deriving DecidableEq

inductive Progression where
  | int
  | long
  | char
  deriving DecidableEq

inductive StepType where
  | int
  | long
  deriving DecidableEq

inductive ValueType where
  | other
  | int
  | long
  deriving DecidableEq

inductive LiteralType where
  | other
  | int
  | long
  deriving DecidableEq

inductive ArgumentAction where
  | convert
  | intLiteralAsInt
  | intLiteralAsLong
  | longLiteralAsLong
  | intLiteralOutOfRange
  | longLiteralRequiresLong
  | valueRequiresInt
  | valueRequiresLong
  deriving DecidableEq

structure Receiver where
  receiverType : ReceiverType
  isCharRangeExpr : Bool
  isUnsignedRangeExpr : Bool
  isRangeExpr : Bool
  resolvedLong : Bool
  deriving DecidableEq

structure Plan where
  progression : Progression
  stepType : StepType
  argumentAction : ArgumentAction
  deriving DecidableEq

def selectProgression (receiver : Receiver) : Option Progression :=
  match receiver.receiverType with
  | .intRange | .intProgression => some .int
  | .longRange | .longProgression => some .long
  | .charRange | .charProgression => some .char
  | .other =>
    if receiver.isCharRangeExpr then some .char
    else if receiver.isUnsignedRangeExpr then none
    else if receiver.isRangeExpr then some (if receiver.resolvedLong then .long else .int)
    else none

def progressionStepType : Progression → StepType
  | .long => .long
  | .int | .char => .int

def fitsInt32 (bits : UInt64) : Bool :=
  let highBits := bits >>> 31
  highBits == 0 || highBits == 0x1FFFFFFFF

def selectArgumentAction
    (stepType : StepType)
    (literalType : LiteralType)
    (valueType : ValueType)
    (valueBits : UInt64) : ArgumentAction :=
  match literalType, stepType with
  | .int, .long => .intLiteralAsLong
  | .int, .int => if fitsInt32 valueBits then .intLiteralAsInt else .intLiteralOutOfRange
  | .long, .long => .longLiteralAsLong
  | .long, .int => .longLiteralRequiresLong
  | .other, .int =>
    if valueType == .int then .convert else .valueRequiresInt
  | .other, .long =>
    if valueType == .long then .convert else .valueRequiresLong

def plan
    (receiver : Receiver)
    (literalType : LiteralType)
    (valueType : ValueType)
    (valueBits : UInt64) : Option Plan :=
  match selectProgression receiver with
  | none => none
  | some progression =>
    let stepType := progressionStepType progression
    some ⟨progression, stepType, selectArgumentAction stepType literalType valueType valueBits⟩

theorem typed_receiver_precedes_expression_hints :
    selectProgression ⟨.intRange, true, true, true, true⟩ = some .int ∧
    selectProgression ⟨.longProgression, false, true, true, false⟩ = some .long ∧
    selectProgression ⟨.charRange, false, false, false, false⟩ = some .char := by
  decide

theorem expression_hints_choose_supported_progressions :
    selectProgression ⟨.other, true, false, true, false⟩ = some .char ∧
    selectProgression ⟨.other, false, false, true, true⟩ = some .long ∧
    selectProgression ⟨.other, false, false, true, false⟩ = some .int ∧
    selectProgression ⟨.other, false, true, true, true⟩ = none ∧
    selectProgression ⟨.other, false, false, false, false⟩ = none := by
  decide

theorem int_literal_range_is_signed_32_bit :
    fitsInt32 0x000000007FFFFFFF &&
    fitsInt32 0xFFFFFFFF80000000 &&
    !fitsInt32 0x0000000080000000 &&
    !fitsInt32 0xFFFFFFFF7FFFFFFF := by
  decide

theorem integer_literal_and_value_argument_actions :
    selectArgumentAction .int .int .int 0x000000007FFFFFFF = .intLiteralAsInt ∧
    selectArgumentAction .int .int .int 0x0000000080000000 = .intLiteralOutOfRange ∧
    selectArgumentAction .int .long .other 0 = .longLiteralRequiresLong ∧
    selectArgumentAction .long .long .other 0 = .longLiteralAsLong ∧
    selectArgumentAction .long .int .other 0x0000000080000000 = .intLiteralAsLong ∧
    selectArgumentAction .int .other .int 0 = .convert ∧
    selectArgumentAction .int .other .long 0 = .valueRequiresInt ∧
    selectArgumentAction .long .other .int 0 = .valueRequiresLong ∧
    selectArgumentAction .long .other .long 0 = .convert ∧
    selectArgumentAction .int .other .other 0 = .valueRequiresInt := by
  decide

end ParserProofs.JVMRangeStepPlan
