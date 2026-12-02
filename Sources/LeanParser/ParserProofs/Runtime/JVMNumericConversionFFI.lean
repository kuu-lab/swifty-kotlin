import ParserProofs.JVMNumericConversion

namespace ParserProofs.Runtime.JVMNumericConversionFFI

open ParserProofs.JVMNumericConversion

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

@[export kswiftk_lean_jvm_numeric_conversion]
def encodePlan (sourceTag targetTag : UInt8) : UInt32 :=
  match decodeKind sourceTag, decodeKind targetTag with
  | some source, some target =>
    let result := plan source target
    -- The low byte is the success flag. Steps follow in emission order, with zero padding.
    let steps : UInt32 := result.steps.foldr
      (fun step (rest : UInt32) => (rest <<< (8 : UInt32)) ||| (stepByte step).toUInt32) 0
    (steps <<< (8 : UInt32)) ||| (if result.supported then (1 : UInt32) else 0)
  | _, _ => 0xFFFFFFFF

@[export kswiftk_lean_jvm_narrowing_opcode]
def encodeNarrowing (tag : UInt8) : UInt8 :=
  ((decodeKind tag).bind narrowing |>.map Opcode.byte).getD 0

end ParserProofs.Runtime.JVMNumericConversionFFI
