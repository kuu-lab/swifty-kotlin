import ParserProofs.CoroutineCallLoweringPlans

namespace ParserProofs.Runtime.SuspendObjectEntryScan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  registrations : Array UInt64

/- The type count and type IDs are followed by three-word events:
   (0, expression, literal bits), (1, source, target),
   (2, type expression, slot expression), (3, slot expression, KIR index). -/
private def decode (words : Array UInt64) : Option (Std.HashSet UInt64 × Array SuspendObjectEntries.Event) := do
  let typeCount := (← words[0]?).toNat
  if typeCount >= words.size then failure else
  let start := typeCount + 1
  let eventWords := words.size - start
  if eventWords % 3 != 0 then failure else
  let mut types : Std.HashSet UInt64 := {}
  for i in [1:start] do
    types := types.insert (← words[i]?)
  let mut events := Array.mkEmpty (eventWords / 3)
  for i in [0:eventWords / 3] do
    let offset := start + 3 * i
    let tag ← words[offset]?
    let first ← words[offset + 1]?
    let second ← words[offset + 2]?
    let event ← match tag with
      | 0 => some (.literal first second)
      | 1 => some (.copy first second)
      | 2 => some (.interface first second)
      | 3 => some (.method first second)
      | _ => none
    events := events.push event
  return (types, events)

-- @describe word
def run (input : Input) : Result :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some (types, events) => ⟨1, SuspendObjectEntries.plan types events⟩

end ParserProofs.Runtime.SuspendObjectEntryScan
