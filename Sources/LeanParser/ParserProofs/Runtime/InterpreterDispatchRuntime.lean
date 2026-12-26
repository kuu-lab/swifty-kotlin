import ParserProofs.InterpreterCallee

namespace ParserProofs.Runtime.InterpreterCallee

open ParserProofs.InterpreterCallee

structure ScanInput where
  bytes : ByteArray
  linkNameLength : UInt64
  namePartCount : UInt64
  hasBody : Bool
  hasSignature : Bool
  hasReceiver : Bool
  contextReceiverCount : UInt64
  parameterCount : UInt64
  firstParameterType : UInt64
  stringType : UInt64

structure ScanResult where
  kind : Callee

-- @describe word ParserProofs.Runtime.InterpreterCallee.run
def run (input : ScanInput) : ScanResult :=
  let split := input.linkNameLength.toNat
  let linkName := (String.fromUTF8? (input.bytes.extract 0 split)).getD ""
  let symbolName := (String.fromUTF8? (input.bytes.extract split input.bytes.size)).getD ""
  let signature := if !input.hasSignature then none else
    some ⟨input.hasReceiver, input.contextReceiverCount, input.parameterCount,
      input.firstParameterType⟩
  let callee := resolveCallee input.hasBody linkName symbolName input.namePartCount
    signature input.stringType
  ⟨callee⟩

end ParserProofs.Runtime.InterpreterCallee

namespace ParserProofs.Runtime.InterpreterEquality

structure Input where
  comparison : UInt8
  lhsKind : UInt8
  rhsKind : UInt8
  lhsBits : UInt64
  rhsBits : UInt64
  peerFlag : UInt64

structure Result where
  outcome : UInt8
  deriving DecidableEq

private inductive Outcome where
  | value (equal : Bool)
  | expectedInteger
  | hostEquality

private def compareWords (input : Input) (equal : UInt64 → UInt64 → Bool) : Outcome :=
  if input.lhsKind == 1 && input.rhsKind == 1 then
    .value (equal input.lhsBits input.rhsBits)
  else
    .expectedInteger

private def compareNullable (input : Input) (peerNullable : Bool) (compare : Unit → Outcome) : Outcome :=
  let lhsNull := input.lhsKind == 0
  let rhsNull := peerNullable && input.rhsKind == 0
  if lhsNull || rhsNull then .value (lhsNull && rhsNull) else compare ()

private def boxedFloat (lhs rhs : UInt64) : Bool :=
  let a := lhs.toUInt32
  let b := rhs.toUInt32
  a == b || ((Float32.ofBits a).isNaN && (Float32.ofBits b).isNaN)

private def boxedDouble (lhs rhs : UInt64) : Bool :=
  lhs == rhs || ((Float.ofBits lhs).isNaN && (Float.ofBits rhs).isNaN)

private def comparePrimitive (input : Input) : Outcome :=
  let peerFlag := input.peerFlag
  if peerFlag.toInt64 < 2 then
    compareNullable input (peerFlag != 0) fun () =>
      if input.lhsKind == 1 && input.rhsKind == 1 then
        .value (input.lhsBits == input.rhsBits)
      else
        .hostEquality
  else
    compareNullable input (peerFlag == 4 || peerFlag == 5) fun () =>
      if peerFlag == 2 || peerFlag == 4 then
        compareWords input fun a b => Float.ofBits a == Float.ofBits b
      else
        compareWords input fun a b => Float32.ofBits a.toUInt32 == Float32.ofBits b.toUInt32

private def compare (input : Input) : Outcome :=
  match input.comparison with
  | 0 => compareWords input boxedFloat
  | 1 => compareWords input boxedDouble
  | 2 => compareNullable input true fun () => compareWords input boxedFloat
  | 3 => compareNullable input true fun () => compareWords input boxedDouble
  | _ => comparePrimitive input

-- @describe scalar ParserProofs.Runtime.InterpreterEquality.run
def run (input : Input) : Result :=
  let negate := input.comparison == 5
  match compare input with
  | .value equal => ⟨if equal != negate then 1 else 0⟩
  | .expectedInteger => ⟨2⟩
  | .hostEquality => ⟨if negate then 4 else 3⟩

end ParserProofs.Runtime.InterpreterEquality
