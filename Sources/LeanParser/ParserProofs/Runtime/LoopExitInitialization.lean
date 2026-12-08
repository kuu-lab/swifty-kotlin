/-
Record-shaped loop exit initialization verdict for the generated word binding.
Input: count, then per-exit 1 when the variable is present and initialized on that exit.
-/
import ParserProofs.LoopExitInitialization

namespace ParserProofs.Runtime.LoopExitInitialization

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  confirmed : UInt8
  valid : UInt8

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count
  let exits := (List.range count).map fun index => wordAt words (1 + index) == 1
  ⟨if confirmedAtExits exits then 1 else 0, if valid then 1 else 0⟩

end ParserProofs.Runtime.LoopExitInitialization
