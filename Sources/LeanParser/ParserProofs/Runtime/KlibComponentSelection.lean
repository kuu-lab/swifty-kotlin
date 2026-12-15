import ParserProofs.KlibComponentSelection

namespace ParserProofs.Runtime.KlibComponentSelection

structure Input where
  flags : ByteArray

structure Result where
  index : Option Nat

-- @describe word
def run (input : Input) : Result :=
  ⟨ParserProofs.KlibComponentSelection.select input.flags.data⟩

end ParserProofs.Runtime.KlibComponentSelection
