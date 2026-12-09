/-
Record-shaped layout key slots parse for the generated scan binding.
The trailing array is `[pairCount, warningCount, pairs..., warnings...]` with
4 words per pair (keyStart, keyEnd, negative, magnitude) and 3 words per
warning (entryStart, entryEnd, reasonCode).
-/
import ParserProofs.LayoutKeySlots

namespace ParserProofs.Runtime.LayoutKeySlots

open ParserProofs.LayoutKeySlots ParserProofs.JSONRPCFrame

structure Input where
  bytes : ByteArray
  separator : UInt64

structure Result where
  words : Array UInt64

private def reasonCode : SlotWarningReason → Nat
  | .missingAt => 1
  | .trailingAt => 2
  | .integerConversion => 3
  | .emptyKey => 4

private def encodePair (pair : KeySlotPair) : Array UInt64 :=
  #[UInt64.ofNat pair.keyStart, UInt64.ofNat pair.keyEnd, if pair.negative then 1 else 0, UInt64.ofNat pair.magnitude]

private def encodeWarning (warning : KeySlotWarning) : Array UInt64 :=
  #[UInt64.ofNat warning.entryStart, UInt64.ofNat warning.entryEnd, UInt64.ofNat (reasonCode warning.reason)]

-- @describe word
def run (input : Input) : Result :=
  let plan := parseKeySlots (ByteInput.ofArray input.bytes) (UInt8.ofNat input.separator.toNat)
  let words := Id.run do
    let mut words := #[UInt64.ofNat plan.pairs.length, UInt64.ofNat plan.warnings.length]
    for pair in plan.pairs do
      for word in encodePair pair do
        words := words.push word
    for warning in plan.warnings do
      for word in encodeWarning warning do
        words := words.push word
    return words
  ⟨words⟩

end ParserProofs.Runtime.LayoutKeySlots
