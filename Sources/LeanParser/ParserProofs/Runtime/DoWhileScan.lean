/-
Record-shaped do-while keyword scan for the generated word binding.
Input is the token-class array (the generated scan framing carries the count).
-/
import ParserProofs.DoWhileScan

namespace ParserProofs.Runtime.DoWhileScan

open ParserProofs

structure Input where
  tokens : Array UInt64
  startIndex : UInt64

structure Result where
  encoded : UInt64

-- @describe word
def run (input : Input) : Result :=
  let classes : Nat → Nat := fun i =>
    if h : i < input.tokens.size then (input.tokens[i]).toNat else 0
  let result := dwsFindWhile classes input.tokens.size input.startIndex.toNat
  ⟨match result with
   | some i => UInt64.ofNat (i + 1)
   | none => 0⟩

end ParserProofs.Runtime.DoWhileScan
