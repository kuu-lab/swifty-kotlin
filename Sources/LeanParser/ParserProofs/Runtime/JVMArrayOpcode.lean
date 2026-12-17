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

-- @describe scalar
def run (input : Input) : Result :=
  ⟨loadOpcode input.carrier + if input.store then 0x21 else 0⟩

theorem store_offset (carrier : ArrayOpcodeCarrier) :
    (run ⟨carrier, true⟩).opcode = (run ⟨carrier, false⟩).opcode + 0x21 := by
  simp [run]

end ParserProofs.Runtime.JVMArrayOpcode
