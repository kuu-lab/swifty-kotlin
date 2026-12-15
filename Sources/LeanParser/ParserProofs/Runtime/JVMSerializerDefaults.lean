namespace ParserProofs.Runtime.JVMSerializerDefaults

structure Input where
  typeTag : UInt8
  nullability : UInt8
  literalTag : UInt8
  negated : Bool
  bits : UInt64

structure Result where
  kind : UInt8
  nullable : Bool
  defaultTag : UInt8
  bits : UInt64
  deriving DecidableEq

private inductive Kind where
  | boolean | byte | short | char | int | long | float | double | string

private def decodeType : UInt8 → Option Kind
  | 1 => some .boolean
  | 2 => some .char
  | 3 => some .int
  | 4 => some .long
  | 5 => some .float
  | 6 => some .double
  | 11 => some .byte
  | 12 => some .short
  | 13 => some .string
  | _ => none

private def Kind.tag : Kind → UInt8
  | .boolean => 1
  | .byte => 2
  | .short => 3
  | .char => 4
  | .int => 5
  | .long => 6
  | .float => 7
  | .double => 8
  | .string => 9

private def fitsInt32 (bits : UInt64) : Bool :=
  bits ≤ 0x7fffffff || bits ≥ 0xffffffff80000000

private def defaultValue (kind : Kind) (nullable : Bool) (input : Input) : Option (UInt8 × UInt64) :=
  let bits := input.bits
  let signedBits := if input.negated then 0 - bits else bits
  match kind, input.literalTag, input.negated with
  | _, 0, false => some (0, 0)
  | _, 11, false => if nullable then some (11, 0) else none
  | .boolean, 1, false => some (1, bits)
  | .char, 4, false => if bits ≤ 0x7fffffff then some (5, bits) else none
  | .byte, 5, _ | .short, 5, _ | .int, 5, _ =>
    if fitsInt32 signedBits then some (5, signedBits) else none
  | .long, 5, _ | .long, 6, _ => some (6, signedBits)
  | .float, 7, false => some (7, bits)
  | .float, 7, true => some (7, bits ^^^ 0x80000000)
  | .double, 8, false => some (8, bits)
  | .double, 8, true => some (8, bits ^^^ 0x8000000000000000)
  | .string, 9, false => some (9, bits)
  | _, _, _ => none

-- @describe word
def run (input : Input) : Result :=
  if input.nullability > 1 then ⟨0, false, 0, 0⟩
  else
    match decodeType input.typeTag with
    | none => ⟨0, false, 0, 0⟩
    | some kind =>
      let nullable := input.nullability == 1
      match defaultValue kind nullable input with
      | none => ⟨0, false, 0, 0⟩
      | some (tag, bits) => ⟨kind.tag, nullable, tag, bits⟩

theorem rejectsPlatformType (typeTag literalTag : UInt8) (negated : Bool) (bits : UInt64) :
    run ⟨typeTag, 2, literalTag, negated, bits⟩ = ⟨0, false, 0, 0⟩ := by rfl

example : run ⟨13, 1, 11, false, 0⟩ = ⟨9, true, 11, 0⟩ := by decide
example : run ⟨13, 0, 11, false, 0⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨10, 0, 0, false, 0⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨3, 0, 5, false, 0x7fffffff⟩ = ⟨5, false, 5, 0x7fffffff⟩ := by decide
example : run ⟨3, 0, 5, false, 0x80000000⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨3, 0, 5, true, 0x80000000⟩ = ⟨5, false, 5, 0xffffffff80000000⟩ := by decide
example : run ⟨3, 0, 5, true, 0x80000001⟩ = ⟨0, false, 0, 0⟩ := by decide
example : run ⟨4, 0, 6, true, 0x8000000000000000⟩ = ⟨6, false, 6, 0x8000000000000000⟩ := by decide
example : run ⟨5, 0, 7, true, 0⟩ = ⟨7, false, 7, 0x80000000⟩ := by decide
example : run ⟨6, 0, 8, true, 0⟩ = ⟨8, false, 8, 0x8000000000000000⟩ := by decide
example : run ⟨13, 0, 9, true, 0⟩ = ⟨0, false, 0, 0⟩ := by decide

end ParserProofs.Runtime.JVMSerializerDefaults
