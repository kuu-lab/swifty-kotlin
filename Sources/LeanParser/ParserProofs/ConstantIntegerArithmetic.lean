import Init.Data.BitVec.Lemmas

namespace ParserProofs.ConstantIntegerArithmetic

inductive Width where
  | int32 | int64

def Width.bits : Width → Nat
  | .int32 => 32
  | .int64 => 64

inductive Operation where
  | add | subtract | multiply | divide | remainder
  | bitwiseAnd | bitwiseOr | bitwiseXor | shl | shr | ushr
  | signedNarrow | unsignedNarrow | narrowedShr

def shiftCount (width : Width) (rhs : BitVec 64) : Nat :=
  rhs.toNat % width.bits

-- KIR carries signed operands in 64-bit slots. Signed division, remainder,
-- and arithmetic right shift consume those slots before narrowing the result.
def evaluate (width : Width) (op : Operation) (lhs rhs : BitVec 64) :
    Option (BitVec width.bits) :=
  match op with
  | .add => some ((lhs + rhs).signExtend width.bits)
  | .subtract => some ((lhs - rhs).signExtend width.bits)
  | .multiply => some ((lhs * rhs).signExtend width.bits)
  | .divide =>
    if rhs = 0 then none else some (BitVec.ofInt width.bits (lhs.toInt.tdiv rhs.toInt))
  | .remainder =>
    if rhs = 0 then none else some (BitVec.ofInt width.bits (lhs.toInt.tmod rhs.toInt))
  | .bitwiseAnd => some ((lhs &&& rhs).signExtend width.bits)
  | .bitwiseOr => some ((lhs ||| rhs).signExtend width.bits)
  | .bitwiseXor => some ((lhs ^^^ rhs).signExtend width.bits)
  | .shl => some ((lhs <<< shiftCount width rhs).signExtend width.bits)
  | .shr => some ((lhs.sshiftRight (shiftCount width rhs)).signExtend width.bits)
  | .ushr => some ((lhs.setWidth width.bits) >>> shiftCount width rhs)
  | .signedNarrow | .unsignedNarrow => some (lhs.setWidth width.bits)
  | .narrowedShr => some ((lhs.setWidth width.bits).sshiftRight (shiftCount width rhs))

def evaluateWord (width : Width) (op : Operation) (lhs rhs : BitVec 64) : Option (BitVec 64) :=
  (evaluate width op lhs rhs).map fun result =>
    match op with
    | .unsignedNarrow => result.zeroExtend 64
    | _ => result.signExtend 64

end ParserProofs.ConstantIntegerArithmetic
