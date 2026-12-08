import Init.Data.SInt.Basic

namespace ParserProofs.Runtime.JVMAnnotationPrimitive

structure Input where
  sourceTag : UInt8
  targetTag : UInt8
  isTaggedIntegral : UInt8
  intBits : UInt32

structure Result where
  decision : UInt8

/- The input tags are JVM annotation element_value tags. The result is 0 (reject),
   1 (keep), 2 (widen to Long), or the tag to attach to an Int payload. -/
private def narrow (tag : UInt8) (number lower upper : Int) : UInt8 :=
  if lower ≤ number ∧ number ≤ upper then tag else 0

def decideConstant (sourceTag targetTag : UInt8) (number : Int) : UInt8 :=
  match sourceTag, targetTag with
  | 73, 66 => narrow 66 number (-128) 127
  | 73, 67 => narrow 67 number 0 65535
  | 73, 83 => narrow 83 number (-32768) 32767
  | 73, 74 => 2
  | 73, 73 | 74, 74 | 70, 70 | 68, 68 | 90, 90 | 115, 115 => 1
  | _, _ => 0

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match input.isTaggedIntegral with
  | 0 => decideConstant input.sourceTag input.targetTag input.intBits.toInt32.toInt
  | 1 =>
    match input.sourceTag, input.targetTag with
    | 66, 66 | 67, 67 | 83, 83 => 1
    | _, _ => 0
  | _ => 0⟩

theorem int_to_byte_iff (number : Int) :
    decideConstant 73 66 number = 66 ↔ -128 ≤ number ∧ number ≤ 127 := by
  by_cases h : -128 ≤ number ∧ number ≤ 127 <;> simp [decideConstant, narrow, h]

theorem int_to_char_iff (number : Int) :
    decideConstant 73 67 number = 67 ↔ 0 ≤ number ∧ number ≤ 65535 := by
  by_cases h : 0 ≤ number ∧ number ≤ 65535 <;> simp [decideConstant, narrow, h]

theorem int_to_short_iff (number : Int) :
    decideConstant 73 83 number = 83 ↔ -32768 ≤ number ∧ number ≤ 32767 := by
  by_cases h : -32768 ≤ number ∧ number ≤ 32767 <;> simp [decideConstant, narrow, h]

theorem int_to_long (bits : UInt32) : (run ⟨73, 74, 0, bits⟩).decision = 2 := rfl

end ParserProofs.Runtime.JVMAnnotationPrimitive
