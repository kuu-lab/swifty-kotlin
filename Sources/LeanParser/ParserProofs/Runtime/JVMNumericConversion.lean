/-
Record-shaped JVM numeric conversion plan for the generated scalar binding.
-/
import ParserProofs.JVMNumericConversion

namespace ParserProofs.Runtime.JVMNumericConversion

open ParserProofs.JVMNumericConversion

structure Input where
  sourceTag : UInt8
  targetTag : UInt8

structure Result where
  plan : UInt32

def decodeKind : UInt8 → Option Kind
  | 0 => some .int
  | 1 => some .long
  | 2 => some .float
  | 3 => some .double
  | 4 => some .boolean
  | 5 => some .byte
  | 6 => some .short
  | 7 => some .char
  | 8 => some .uint
  | 9 => some .ulong
  | 10 => some .ubyte
  | 11 => some .ushort
  | 12 => some .unit
  | _ => none

def stepByte : Step → UInt8
  | .opcode op => op.byte
  | .mask8 => 1
  | .mask16 => 2
  | .mask32 => 3
  | .uintToDouble => 4
  | .ulongToDouble => 5
  | .doubleToUInt => 6
  | .doubleToULong => 7

-- @describe scalar
def run (input : Input) : Result :=
  match decodeKind input.sourceTag, decodeKind input.targetTag with
  | some source, some target =>
    let result := plan source target
    let steps : UInt32 := result.steps.foldr
      (fun step (rest : UInt32) => (rest <<< (8 : UInt32)) ||| (stepByte step).toUInt32) 0
    ⟨(steps <<< (8 : UInt32)) ||| (if result.supported then (1 : UInt32) else 0)⟩
  | _, _ => ⟨0xFFFFFFFF⟩

end ParserProofs.Runtime.JVMNumericConversion
