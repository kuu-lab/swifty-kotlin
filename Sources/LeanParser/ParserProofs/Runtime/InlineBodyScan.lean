/-
Record-shaped inline body scan for the generated word binding.
-/
import ParserProofs.InlineBodyScan

namespace ParserProofs.Runtime.InlineBodyScan

open ParserProofs

structure Input where
  words : Array UInt64
  flags : UInt64

structure Result where
  consumed : UInt64

-- @describe word
def run (input : Input) : Result :=
  let flags := input.flags.toNat
  let params : IBSParams := {
    inBlock := flags % 2 == 1
    stopElse := (flags / 2) % 2 == 1
    stopCF := (flags / 4) % 2 == 1
    stopComma := (flags / 8) % 2 == 1
  }
  ⟨UInt64.ofNat (ibsScan params (input.words.toList.map UInt64.toNat))⟩

end ParserProofs.Runtime.InlineBodyScan
