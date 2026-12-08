/-
Record-shaped LSP const-removal edit range for the generated scan binding.
-/
import ParserProofs.LSPEditRange

namespace ParserProofs.Runtime.LSPEditRangeConst

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  first : UInt64
  second : UInt64

private def decodeTokens (words : Array UInt64) : List LSPEditToken :=
  let count := words.size / 4
  (List.range count).map fun i =>
    let base := 4 * i
    let cls := words[base]!.toNat
    let flags := words[base + 1]!.toNat
    ⟨cls, flags % 2, (flags / 2) % 2, (flags / 4) % 2, words[base + 2]!.toNat, words[base + 3]!.toNat⟩

-- @describe word
def run (input : Input) : Result :=
  match constRemoval (decodeTokens input.words) with
  | none => ⟨0, 0, 0⟩
  | some (a, b) => ⟨1, UInt64.ofNat a, UInt64.ofNat b⟩

end ParserProofs.Runtime.LSPEditRangeConst
