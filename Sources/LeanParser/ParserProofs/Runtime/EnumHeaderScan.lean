/-
Record-shaped enum header scan for the generated word binding.
-/
import ParserProofs.EnumHeaderScan

namespace ParserProofs.Runtime.EnumHeaderScan

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  bodyFound : UInt8
  index : UInt64

-- @describe word
def run (input : Input) : Result :=
  let outcome := ehScanHeader (input.words.toList.map UInt64.toNat)
  ⟨match outcome with
   | .bodyFound _ => 1
   | .noBody _ => 0,
   match outcome with
   | .bodyFound index => UInt64.ofNat index
   | .noBody index => UInt64.ofNat index⟩

end ParserProofs.Runtime.EnumHeaderScan
