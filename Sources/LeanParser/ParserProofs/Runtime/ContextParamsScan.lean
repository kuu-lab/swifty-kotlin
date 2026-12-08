/-
Record-shaped context parameters scan for the generated word binding.
Output reproduces the original ABI layout: success flag, comma count, the
comma positions, then the closing index. Failure is the single word 0.
-/
import ParserProofs.ContextParamsScan

namespace ParserProofs.Runtime.ContextParamsScan

open ParserProofs

structure Input where
  tokens : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  match cpScan (input.tokens.toList.map UInt64.toNat) with
  | .failure => ⟨#[0]⟩
  | .success commas closeIdx =>
    ⟨(([1, UInt64.ofNat commas.length] ++ commas.map UInt64.ofNat) ++ [UInt64.ofNat closeIdx]).toArray⟩

end ParserProofs.Runtime.ContextParamsScan
