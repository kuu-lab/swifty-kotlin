/-
Record-shaped inline label relocation for the generated scan binding. Input is
`[first, limit, sources...]`; the trailing array reproduces the original
`[nextLabel, (source, target)...]` encoding. A failed plan (label overflow)
reports valid = 0.
-/
import ParserProofs.InlineLabelRelocation

namespace ParserProofs.Runtime.InlineLabelRelocation

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let wordAt := fun index => (input.words.getD index 0).toNat
  let first := wordAt 0
  let limit := wordAt 1
  let sources := ((input.words.toList.drop 2).map UInt64.toNat)
  match InlineLabelRelocation.plan sources first limit with
  | none => ⟨0, #[]⟩
  | some result =>
    let encoded : List UInt64 := UInt64.ofNat result.nextLabel ::
      (result.entries.flatMap fun (source, target) => [UInt64.ofNat source, UInt64.ofNat target])
    ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.InlineLabelRelocation
