/-
Record-shaped LSP override-insertion edit range for the generated scan binding.
Tokens arrive as flat 4-words-per-token words (cls, packed flags, startPos, endPos);
flags bit 0 = fileMatch, bit 1 = inRange, bit 2 = gapWS.
-/
import ParserProofs.LSPEditRange

namespace ParserProofs.Runtime.LSPEditRangeOverride

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  status : UInt64
  pos : UInt64

private def decodeTokens (words : Array UInt64) : List LSPEditToken :=
  let count := words.size / 4
  (List.range count).map fun i =>
    let base := 4 * i
    let cls := words[base]!.toNat
    let flags := words[base + 1]!.toNat
    ⟨cls, flags % 2, (flags / 2) % 2, (flags / 4) % 2, words[base + 2]!.toNat, words[base + 3]!.toNat⟩

-- @describe word
def run (input : Input) : Result :=
  match overrideInsertion (decodeTokens input.words) with
  | none => ⟨0, 0⟩
  | some pos => ⟨1, UInt64.ofNat pos⟩

end ParserProofs.Runtime.LSPEditRangeOverride
