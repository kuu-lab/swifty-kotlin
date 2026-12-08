import ParserProofs.CompoundContextualArgument

namespace ParserProofs.Runtime.CompoundContextualPlan

open ParserProofs.CompoundContextualArgument

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  hasUniqueExpected : UInt8
  expectedType : UInt64

private def noExpectedType : UInt64 := 0xffffffffffffffff

private def wordAt? (words : Array UInt64) (index : Nat) : Option UInt64 :=
  words[index]?

private def bit (flags n : UInt64) : Bool :=
  (flags / n) % 2 == 1

private def decodeProjectionKind : UInt64 → Option ProjectionKind
  | 0 => some .invariant
  | 1 => some .out
  | 2 => some .input
  | 3 => some .star
  | _ => none

private def decodeProjections :
    Nat → Nat → Array UInt64 → List ProjectionFact → Option (List ProjectionFact × Nat)
  | 0, cursor, _, acc => some (acc.reverse, cursor)
  | count + 1, cursor, words, acc => do
      let originalWord ← wordAt? words cursor
      let expectedWord ← wordAt? words (cursor + 1)
      let containsNothingWord ← wordAt? words (cursor + 2)
      let equalWord ← wordAt? words (cursor + 3)
      let original ← decodeProjectionKind originalWord
      let expected ← decodeProjectionKind expectedWord
      decodeProjections count (cursor + 4) words
        (⟨original, expected, containsNothingWord != 0, equalWord != 0⟩ :: acc)

private def decodeCandidates :
    Nat → Nat → Array UInt64 → List CandidateFact → Option (List CandidateFact × Nat)
  | 0, cursor, _, acc => some (acc.reverse, cursor)
  | count + 1, cursor, words, acc => do
      let flags ← wordAt? words cursor
      let expectedType ← wordAt? words (cursor + 1)
      let projectionCount ← wordAt? words (cursor + 2)
      if expectedType >= 0x100000000 then
        none
      else
        let projectionStart := cursor + 3
        let (projections, nextCursor) ← decodeProjections projectionCount.toNat projectionStart words []
        decodeCandidates count nextCursor words
          (⟨bit flags 1, bit flags 2, bit flags 4, bit flags 8, bit flags 16,
             expectedType.toNat, projections⟩ :: acc)

private def decode (words : Array UInt64) : Option (Bool × List CandidateFact) := do
  let flags ← wordAt? words 0
  let candidateCount ← wordAt? words 1
  let (candidates, cursor) ← decodeCandidates candidateCount.toNat 2 words []
  if cursor == words.size then
    some (bit flags 1, candidates)
  else
    none

-- @describe word
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, 0, noExpectedType⟩
  | some (originalIsError, candidates) =>
      match uniqueExpectedType originalIsError candidates with
      | some type => ⟨1, 1, type.toUInt64⟩
      | none => ⟨1, 0, noExpectedType⟩

end ParserProofs.Runtime.CompoundContextualPlan
