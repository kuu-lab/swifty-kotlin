/-
Record-shaped lambda body statement range scan for the generated scan binding.
-/
import ParserProofs.LambdaBodyRanges

namespace ParserProofs.Runtime.LambdaBodyRanges

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let ranges := ParserProofs.lbScan (input.words.toList.map fun w => w.toNat)
  let encoded := [UInt64.ofNat ranges.length] ++ ranges.flatMap fun (s, e) =>
    [UInt64.ofNat s, UInt64.ofNat e]
  ⟨encoded.toArray⟩

end ParserProofs.Runtime.LambdaBodyRanges
