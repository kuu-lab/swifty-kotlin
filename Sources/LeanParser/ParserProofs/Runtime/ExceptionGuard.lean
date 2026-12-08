/-
Record-shaped exception table planning for the generated word binding.
Input: count, then per-handler 7 words (startPc present/value, endPc present/value,
handlerPc present/value, typeIndex). Output: status header then entries —
[1] when unplannable, [0, count, per-entry start end handler type] otherwise.
-/
import ParserProofs.ExceptionGuard

namespace ParserProofs.Runtime.ExceptionGuard

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  output : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def optional (words : Array UInt64) (presentIndex valueIndex : Nat) : Option Nat :=
  if wordAt words presentIndex != 0 then some (wordAt words valueIndex).toNat else none

private def readHandlers (words : Array UInt64) (count : Nat) : List ExceptionHandlerInput :=
  (List.range count).map fun i =>
    let base := 1 + i * 7
    { startPc := optional words base (base + 1)
      endPc := optional words (base + 2) (base + 3)
      handlerPc := optional words (base + 4) (base + 5)
      typeIndex := (wordAt words (base + 6)).toNat }

private def encodeEntry (entry : ExceptionTableEntry) : List UInt64 :=
  [UInt64.ofNat entry.startPc, UInt64.ofNat entry.endPc, UInt64.ofNat entry.handlerPc, UInt64.ofNat entry.typeIndex]

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := (wordAt words 0).toNat
  let valid := words.size == 1 + count * 7
  let handlers := readHandlers words count
  let output := match planTable handlers with
    | none => [1]
    | some entries => [0, UInt64.ofNat entries.length] ++ entries.flatMap encodeEntry
  ⟨if valid then 1 else 0, output.toArray⟩

end ParserProofs.Runtime.ExceptionGuard
