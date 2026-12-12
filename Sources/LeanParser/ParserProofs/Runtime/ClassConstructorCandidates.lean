import ParserProofs.ClassConstructorCandidates

namespace ParserProofs.Runtime.ClassConstructorCandidates

open ParserProofs.ClassConstructorCandidates

structure ScanInput where
  words : Array UInt64
  existingCount : UInt64

structure ScanResult where
  words : Array UInt64

private def signature (word : UInt64) : Option UInt64 :=
  if word == 0 then none else some word

/-
Two words per existing candidate: signature key, then flags (other owner, hidden, low priority,
companion invoke, in bits 0 through 3). Each visible constructor contributes one signature key.
Zero represents a missing signature. Output is the retained count followed by retained
existing positions and then appended constructor positions, each relative to its input list.
-/
-- @describe word
def run (input : ScanInput) : ScanResult := Id.run do
  let existingCount := input.existingCount.toNat
  if 2 * existingCount > input.words.size then return ⟨#[]⟩
  let mut existing := #[]
  for i in [:existingCount] do
    let flags := input.words[2 * i + 1]!
    if flags > 15 then return ⟨#[]⟩
    existing := existing.push {
      signature := signature input.words[2 * i]!
      otherClassConstructor := flags &&& 1 != 0
      hidden := flags &&& 2 != 0
      lowPriority := flags &&& 4 != 0
      companionInvoke := flags &&& 8 != 0
    }
  let constructors := (input.words.extract (2 * existingCount) input.words.size).map signature
  let (retained, appended) := select existing constructors
  return ⟨#[retained.size.toUInt64] ++ retained.map Nat.toUInt64 ++ appended.map Nat.toUInt64⟩

end ParserProofs.Runtime.ClassConstructorCandidates
