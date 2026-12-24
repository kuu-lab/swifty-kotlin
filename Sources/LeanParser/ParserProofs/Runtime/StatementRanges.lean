/-
Record-shaped statement ranges scan for the generated scan binding.
Ranges are flattened into the trailing array as (start, end) pairs.
-/
import ParserProofs.StatementAndDeclarationShapePlans

namespace ParserProofs.Runtime.StatementRanges

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  ranges : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let ranges := srScan (input.tokens.toList.map UInt64.toNat)
  ⟨ranges.foldl (fun acc (s, e) => acc.push (UInt64.ofNat s) |>.push (UInt64.ofNat e)) #[]⟩

end ParserProofs.Runtime.StatementRanges
