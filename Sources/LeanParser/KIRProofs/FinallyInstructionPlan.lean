namespace ParserProofs

inductive FinallyInstructionKind where
  | other
  | call
  | virtualCall
  | nullAssert
  | rethrow
  deriving DecidableEq, Repr

structure FinallyInstructionPlan where
  requiresGuard : Bool
  routesToOuterHandler : Bool
  deriving DecidableEq, Repr

def FinallyInstructionKind.requiresGuard : FinallyInstructionKind → Bool
  | .call | .virtualCall | .nullAssert | .rethrow => true
  | .other => false

def finallyInstructionPlan (instructions : List FinallyInstructionKind) (hasOuterHandler : Bool) :
    FinallyInstructionPlan :=
  {
    requiresGuard := instructions.any FinallyInstructionKind.requiresGuard
    routesToOuterHandler := hasOuterHandler
  }

theorem finallyInstructionPlan_guard_matches_instruction_scan
    (instructions : List FinallyInstructionKind) (hasOuterHandler : Bool) :
    (finallyInstructionPlan instructions hasOuterHandler).requiresGuard =
      instructions.any FinallyInstructionKind.requiresGuard := by
  rfl

theorem finallyInstructionPlan_routes_to_outer_handler
    (instructions : List FinallyInstructionKind) :
    (finallyInstructionPlan instructions true).routesToOuterHandler = true := by
  rfl

theorem finallyInstructionPlan_rethrows_without_outer_handler
    (instructions : List FinallyInstructionKind) :
    (finallyInstructionPlan instructions false).routesToOuterHandler = false := by
  rfl

end ParserProofs
