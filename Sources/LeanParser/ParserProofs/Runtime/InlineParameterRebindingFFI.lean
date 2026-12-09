import ParserProofs.InlineParameterRebinding
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.InlineParameterRebindingFFI

open ParserProofs.InlineParameterRebinding
open ParserProofs.Runtime.LeanBatch

/- Each row is [tag, destination, operand]. A copy's operand is its source expression.
   A symbol reference's operand is its symbol. Expression and symbol IDs carry Int32 bit patterns. -/
private def readEvents (context count : USize) : IO (Array Event) := do
  let size := count.toNat
  unless size % 3 == 0 do throw (IO.userError "Incomplete inline rebinding event")
  let mut events := Array.mkEmpty (size / 3)
  for offset in [:size:3] do
    let tag ← read context offset.toUSize
    let destination ← read context (offset + 1).toUSize
    let operand ← read context (offset + 2).toUSize
    let event ← match tag with
      | 0 => pure Event.label
      | 1 => pure (Event.copy destination operand)
      | 2 => pure (Event.symbolRef destination operand)
      | 3 => pure (Event.write destination)
      | _ => throw (IO.userError "Invalid inline rebinding event tag")
    events := events.push event
  return events

@[export kswiftk_lean_inline_parameter_rebinding_compute]
def compute (context count : USize) : IO Unit := do
  let events ← readEvents context count
  for symbol in (scan events).toArray do
    append context symbol

end ParserProofs.Runtime.InlineParameterRebindingFFI
