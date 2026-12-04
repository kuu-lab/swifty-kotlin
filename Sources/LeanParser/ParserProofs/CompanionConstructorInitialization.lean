import Init.Data.Array.Lemmas

namespace ParserProofs.CompanionConstructorInitialization

structure GuardPlan where
  companion : UInt32
  afterArguments : Bool
  deriving DecidableEq, Repr

def plan (explicitCompanion blockCompanion : Option UInt32)
    (inlineArguments : Array UInt64) : Option GuardPlan :=
  (explicitCompanion.or blockCompanion).map fun companion =>
    ⟨companion, inlineArguments.any (· == 1)⟩

theorem explicitCompanionTakesPrecedence (explicit : UInt32) (block : Option UInt32)
    (arguments : Array UInt64) :
    (plan (some explicit) block arguments).map GuardPlan.companion = some explicit := rfl

theorem fallsBackToBlockCompanion (block : UInt32) (arguments : Array UInt64) :
    (plan none (some block) arguments).map GuardPlan.companion = some block := rfl

theorem noGuardWithoutCompanion (arguments : Array UInt64) :
    plan none none arguments = none := rfl

theorem guardFollowsArgumentsIffInline (explicit block : Option UInt32)
    (arguments : Array UInt64) (guardPlan : GuardPlan)
    (h : plan explicit block arguments = some guardPlan) :
    guardPlan.afterArguments = true ↔ (1 : UInt64) ∈ arguments := by
  cases explicit <;> cases block <;> simp [plan] at h
  all_goals
    subst guardPlan
    simp [Array.mem_iff_getElem]

end ParserProofs.CompanionConstructorInitialization
