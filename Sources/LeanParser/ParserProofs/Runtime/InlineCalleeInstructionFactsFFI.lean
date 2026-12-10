import ParserProofs.InlineCalleeInstructionFacts
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.InlineCalleeInstructionFactsFFI

open ParserProofs.InlineCalleeInstructionFacts

private def decodeEvent (kind first second : UInt64) : Option Event :=
  match kind.toNat with
  | 0 => if second == 0 then some (.mergeWrite first) else none
  | 1 => if first == 0 && second == 0 then some .returnUnit else none
  | 2 => if first == 0 && second == 0 then some .returnValue else none
  | 3 => if first == 0 && second == 0 then some .returnIfEqual else none
  | 4 => if first ≤ 2 then some (.nonLocalReturn first second) else none
  | _ => none

@[export kswiftk_lean_inline_callee_instruction_facts_compute]
def compute (context inputCount : USize) : IO Unit := do
  let wordCount := inputCount.toNat
  if wordCount < 2 then
    throw (IO.userError "Truncated inline callee instruction facts")
  let functionSymbol ← LeanBatch.read context 0
  let eventCount := (← LeanBatch.read context 1).toNat
  if eventCount > (wordCount - 2) / 3 || wordCount != 2 + eventCount * 3 then
    throw (IO.userError "Invalid inline callee instruction facts length")
  let mut events := Array.mkEmpty eventCount
  for index in [:eventCount] do
    let base := 2 + index * 3
    let kind ← LeanBatch.read context base.toUSize
    let first ← LeanBatch.read context (base + 1).toUSize
    let second ← LeanBatch.read context (base + 2).toUSize
    let some event := decodeEvent kind first second
      | throw (IO.userError "Invalid inline callee instruction fact")
    events := events.push event
  let state := scan functionSymbol events
  let mergeSlots := mergeSlotExprs state
  LeanBatch.append context (UInt64.ofNat state.inlineReturnCount)
  LeanBatch.append context (if state.hasValueReturn then 1 else 0)
  LeanBatch.append context (if state.hasReturnIfEqual then 1 else 0)
  LeanBatch.append context (if state.bodyOwnsNonLocalReturn then 1 else 0)
  LeanBatch.append context (UInt64.ofNat mergeSlots.size)
  for expr in mergeSlots do
    LeanBatch.append context expr

end ParserProofs.Runtime.InlineCalleeInstructionFactsFFI
