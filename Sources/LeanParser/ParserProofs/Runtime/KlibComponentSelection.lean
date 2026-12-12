import ParserProofs.KlibComponentSelection

namespace ParserProofs.Runtime.KlibComponentSelection

structure Input where
  /- One byte per candidate in Swift String order: bit 0 = has manifest, bit 1 = is default. -/
  flags : ByteArray

structure Result where
  indexPlusOne : UInt64

-- @describe word
def run (input : Input) : Result :=
  match ParserProofs.KlibComponentSelection.select input.flags.data with
  | some index => ⟨(index + 1).toUInt64⟩
  | none => ⟨0⟩

end ParserProofs.Runtime.KlibComponentSelection
