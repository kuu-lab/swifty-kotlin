/-
Record-shaped object-literal member range scan for the generated binding.
Input is `[tokenCount, rangeCount, range start/end pairs..., token classes...]`;
the trailing array reproduces the original `[count, (start, end)...]` encoding.
Malformed input reports valid = 0.
-/
import ParserProofs.ObjectLiteralMemberRanges

namespace ParserProofs.Runtime.ObjectLiteralMemberRanges

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def omReadRanges : List Nat → List OMRange
  | startIndex :: endIndex :: rest =>
    { startIndex := startIndex, endIndex := endIndex } :: omReadRanges rest
  | _ => []

-- @describe word
def run (input : Input) : Result :=
  let vals := input.words
  if vals.size < 2 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let tokenCount := wordAt 0
    let rangeCount := wordAt 1
    let expected := 2 + rangeCount * 2 + tokenCount
    if vals.size < expected then ⟨0, #[]⟩
    else
      let rangeWords := (List.range (rangeCount * 2)).map fun i => wordAt (2 + i)
      let tokens := (List.range tokenCount).map fun i => wordAt (2 + rangeCount * 2 + i)
      let ranges := omObjectLiteralMemberRanges tokens (omReadRanges rangeWords)
      let encoded : List UInt64 := UInt64.ofNat ranges.length :: ranges.flatMap fun range =>
        [UInt64.ofNat range.startIndex, UInt64.ofNat range.endIndex]
      ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.ObjectLiteralMemberRanges
