import ParserProofs.NativeAssignmentTargets

set_option warningAsError true

namespace ParserProofs.Runtime.NativeAssignmentTargetsFFI

open ParserProofs.NativeAssignmentTargets

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def sentinel : UInt64 := 18446744073709551615

private def readWord (context : USize) (index : Nat) : UInt64 :=
  readInput context (UInt64.ofNat index)

private def readTarget (value : UInt64) : IO (Option UInt32) := do
  if value == sentinel then
    return none
  if value > 4294967295 then
    throw (IO.userError "native assignment targets contains an invalid expression ID")
  return some (UInt32.ofNat value.toNat)

private def readInstructions (context : USize) (count : Nat) : IO (List Instruction) := do
  let mut reversed := []
  for index in [:count] do
    let offset := 1 + index * 3
    let tag := readWord context offset
    let first ← readTarget (readWord context (offset + 1))
    let second ← readTarget (readWord context (offset + 2))
    let instruction ← match tag with
      | 0 =>
        if first.isSome || second.isSome then
          throw (IO.userError "non-defining native instruction has assignment targets")
        pure .other
      | 1 =>
        match first, second with
        | some target, none => pure (.result target)
        | _, _ => throw (IO.userError "result-defining native instruction has an invalid shape")
      | 2 => pure (.call first second)
      | 3 =>
        match first, second with
        | some target, none => pure (.copy target)
        | _, _ => throw (IO.userError "copy instruction has an invalid target")
      | 4 => pure (.virtualCall first second)
      | _ => throw (IO.userError "unknown native assignment-target instruction tag")
    reversed := instruction :: reversed
  return reversed.reverse

@[export kswiftk_lean_native_assignment_targets_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let total := inputCount.toNat
  if total == 0 then
    throw (IO.userError "native assignment targets input is missing its instruction count")
  let instructionCount := (readWord context 0).toNat
  if total != 1 + instructionCount * 3 then
    throw (IO.userError "native assignment targets input has an invalid record count")
  let instructions ← readInstructions context instructionCount
  let assignments := instructions.map assignedTargets
  let firstSeenTargets := plan instructions
  let mut output := #[UInt64.ofNat instructionCount]
  for targets in assignments do
    output := output.push (UInt64.ofNat targets.length)
    for target in targets do
      output := output.push (UInt64.ofNat target.toNat)
  output := output.push (UInt64.ofNat firstSeenTargets.length)
  for target in firstSeenTargets do
    output := output.push (UInt64.ofNat target.toNat)
  let mut index : UInt64 := 0
  for word in output do
    writeOutput context index word
    index := index + 1
  return UInt64.ofNat output.size

end ParserProofs.Runtime.NativeAssignmentTargetsFFI
