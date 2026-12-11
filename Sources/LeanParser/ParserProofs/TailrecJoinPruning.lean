import Std.Data.HashSet
import ParserProofs.FrontendControlFlow

set_option warningAsError true

namespace ParserProofs.TailrecJoinPruning

open ControlFlowBlocks

private abbrev IndexedInstruction := Nat × FlowInstruction

private def pruneOnce (instructions : Array IndexedInstruction) : Array IndexedInstruction := Id.run do
  let mut targets : Std.HashSet Nat := {}
  for (_, instruction) in instructions do
    if isBranch instruction.kind then
      targets := targets.insert instruction.target

  let mut retained := #[]
  let mut reachable := true
  for entry in instructions do
    let instruction := entry.2
    if instruction.kind == .blockMarker then
      retained := retained.push entry
    else if reachable || (startsBlock instruction.kind && targets.contains instruction.target) then
      retained := retained.push entry
      reachable := !stopsLinearFlow instruction.kind
  return retained

private def prune (instructions : Array IndexedInstruction) : Array IndexedInstruction :=
  let retained := pruneOnce instructions
  if retained.size < instructions.size then prune retained else instructions
termination_by instructions.size

def retainedIndices (instructions : Array FlowInstruction) : Array Nat :=
  let indexed := (Array.range instructions.size).zip instructions
  (prune indexed).map Prod.fst

end ParserProofs.TailrecJoinPruning
