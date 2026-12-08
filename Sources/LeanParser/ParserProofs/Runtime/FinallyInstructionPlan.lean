import ParserProofs.FinallyInstructionPlan

namespace ParserProofs.Runtime.FinallyInstructionPlan

structure Input where
  instructions : Array UInt64
  hasOuterHandler : Bool

structure Result where
  requiresGuard : Bool
  routesToOuterHandler : Bool
  valid : Bool

private def kindOfUInt64 : UInt64 → ParserProofs.FinallyInstructionKind
  | 1 => .call
  | 2 => .virtualCall
  | 3 => .nullAssert
  | 4 => .rethrow
  | _ => .other

-- @describe word
def run (input : Input) : Result :=
  let valid := input.instructions.all (· <= 4)
  let instructions := input.instructions.toList.map kindOfUInt64
  let plan := ParserProofs.finallyInstructionPlan instructions input.hasOuterHandler
  ⟨plan.requiresGuard, plan.routesToOuterHandler, valid⟩

end ParserProofs.Runtime.FinallyInstructionPlan
