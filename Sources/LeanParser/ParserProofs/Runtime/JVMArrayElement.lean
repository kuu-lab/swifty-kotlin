import Std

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

-- @describe word
def run (input : Input) : Result := ⟨classify input.descriptor⟩

end ParserProofs.Runtime.JVMArrayElement
