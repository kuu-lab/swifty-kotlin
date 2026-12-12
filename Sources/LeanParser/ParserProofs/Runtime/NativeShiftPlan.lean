namespace ParserProofs.Runtime.NativeShiftPlan

inductive Builtin where
  | intShl | intShr | intUshr | longShl | longShr | longUshr

inductive Opcode where
  | shl | ashr | lshr

inductive Extension where
  | unchanged | signExtend32 | zeroExtend32

structure Plan where
  amountMask : UInt8
  opcode : Opcode
  operandExtension : Extension := .unchanged
  resultExtension : Extension := .unchanged

def plan : Builtin → Plan
  | .intShl => ⟨31, .shl, .unchanged, .signExtend32⟩
  | .intShr => ⟨31, .ashr, .signExtend32, .unchanged⟩
  | .intUshr => ⟨31, .lshr, .zeroExtend32, .signExtend32⟩
  | .longShl => ⟨63, .shl, .unchanged, .unchanged⟩
  | .longShr => ⟨63, .ashr, .unchanged, .unchanged⟩
  | .longUshr => ⟨63, .lshr, .unchanged, .unchanged⟩

theorem maskedAmountInRange (builtin : Builtin) (amount : Nat) :
    amount &&& (plan builtin).amountMask.toNat < 64 := by
  have bounded : amount &&& (plan builtin).amountMask.toNat ≤ (plan builtin).amountMask.toNat := Nat.and_le_right
  have maskFits : (plan builtin).amountMask.toNat < 64 := by
    cases builtin <;> decide
  exact Nat.lt_of_le_of_lt bounded maskFits

structure Input where
  builtin : UInt8

structure Result where
  amountMask : UInt8
  opcode : UInt8
  operandExtension : UInt8
  resultExtension : UInt8

private def decode : UInt8 → Option Builtin
  | 0 => some .intShl
  | 1 => some .intShr
  | 2 => some .intUshr
  | 3 => some .longShl
  | 4 => some .longShr
  | 5 => some .longUshr
  | _ => none

private def opcodeCode : Opcode → UInt8
  | .shl => 0
  | .ashr => 1
  | .lshr => 2

private def extensionCode : Extension → UInt8
  | .unchanged => 0
  | .signExtend32 => 1
  | .zeroExtend32 => 2

-- @describe scalar
def run (input : Input) : Result :=
  match decode input.builtin with
  | none => ⟨0, 0, 0, 0⟩
  | some builtin =>
    let p := plan builtin
    ⟨p.amountMask, opcodeCode p.opcode, extensionCode p.operandExtension,
      extensionCode p.resultExtension⟩

end ParserProofs.Runtime.NativeShiftPlan
