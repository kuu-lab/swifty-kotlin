/-
Record-shaped scan counting the consumed prefix of a `when` branch body.
`words` is `[signedBodyEnd, signedStart(0), delimiterWord(0), ...]`.
-/
import ParserProofs.WhenBranchBodyEnd

namespace ParserProofs.Runtime.WhenBranchBodyConsumed

open ParserProofs

structure Input where
  words : Array UInt64

structure Result where
  consumed : UInt64

-- @describe word
def run (input : Input) : Result :=
  if input.words.size == 0 || input.words.size % 2 != 1 then
    ⟨0⟩
  else
    let bodyEnd := (input.words.getD 0 0).toInt64
    let tokenCount := input.words.size / 2
    let tokens := (List.range tokenCount).map fun index =>
      ((input.words.getD (2 * index + 1) 0).toInt64,
       (input.words.getD (2 * index + 2) 0).toNat)
    ⟨UInt64.ofNat (wbScanConsumedCount bodyEnd tokens)⟩

end ParserProofs.Runtime.WhenBranchBodyConsumed
