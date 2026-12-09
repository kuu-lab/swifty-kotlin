import Std.Data.HashSet.Basic

namespace ParserProofs.NativeAssignmentTargets

inductive Instruction where
  | other
  | result (target : UInt32)
  | call (result thrownResult : Option UInt32)
  | virtualCall (result thrownResult : Option UInt32)
  | copy (target : UInt32)
  deriving Repr, BEq

def assignedTargets : Instruction → List UInt32
  | .other => []
  | .result target => [target]
  | .call result thrownResult => result.toList ++ thrownResult.toList
  | .virtualCall result thrownResult => result.toList ++ thrownResult.toList
  | .copy target => [target]

private def appendFirst (state : Std.HashSet UInt32 × List UInt32) (target : UInt32) :
    Std.HashSet UInt32 × List UInt32 :=
  let (seen, reversed) := state
  if seen.contains target then state else (seen.insert target, target :: reversed)

def plan (instructions : List Instruction) : List UInt32 :=
  let (_, reversed) := instructions.foldl
    (fun state instruction => (assignedTargets instruction).foldl appendFirst state)
    ({}, [])
  reversed.reverse

theorem call_target_order :
    assignedTargets (.call (some 4) (some 9)) = [4, 9] := rfl

theorem virtual_call_target_order :
    assignedTargets (.virtualCall (some 6) (some 10)) = [6, 10] := rfl

theorem first_target_order_survives_copy_and_throw_duplicates :
    plan [
      .result 4,
      .call (some 9) (some 12),
      .copy 9,
      .virtualCall (some 4) (some 15),
      .copy 12
    ] = [4, 9, 12, 15] := by
  native_decide

theorem assignment_targets_preserve_duplicates_within_instruction :
    assignedTargets (.call (some 4) (some 4)) = [4, 4] := rfl

end ParserProofs.NativeAssignmentTargets
