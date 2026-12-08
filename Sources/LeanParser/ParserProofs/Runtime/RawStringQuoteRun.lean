/-
Record-shaped raw string quote-run body length for the generated scalar binding.
-/
import ParserProofs.RawStringQuoteRun

namespace ParserProofs.Runtime.RawStringQuoteRun

open ParserProofs

structure Input where
  length : UInt64

structure Result where
  bodyEnd : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨UInt64.ofNat (RawStringQuoteRun.split input.length.toNat).bodyEnd⟩

end ParserProofs.Runtime.RawStringQuoteRun
