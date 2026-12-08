/-
Record-shaped unclosed-statement-delimiter scan for the generated scan binding.
-/
import ParserProofs.UnclosedStatementDelimiter

namespace ParserProofs.Runtime.UnclosedStatementDelimiter

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  unclosed : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨if usdScanWords (input.words.toList.map (·.toNat)) then 1 else 0⟩

end ParserProofs.Runtime.UnclosedStatementDelimiter
