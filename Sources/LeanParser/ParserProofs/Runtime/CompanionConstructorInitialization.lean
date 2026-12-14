import ParserProofs.CompanionConstructorInitialization

namespace ParserProofs.Runtime.CompanionConstructorInitialization

structure Input where
  inlineArguments : Array UInt64
  explicitCompanion : UInt32
  blockCompanion : UInt32

structure Result where
  companion : UInt32
  afterArguments : Bool

private def absentSymbol : UInt32 := 0xffffffff

private def candidate (symbol : UInt32) : Option UInt32 :=
  if symbol == absentSymbol then none else some symbol

-- @describe word
def run (input : Input) : Result :=
  match ParserProofs.CompanionConstructorInitialization.plan
      (candidate input.explicitCompanion) (candidate input.blockCompanion) input.inlineArguments with
  | none => ⟨absentSymbol, false⟩
  | some guardPlan => ⟨guardPlan.companion, guardPlan.afterArguments⟩

end ParserProofs.Runtime.CompanionConstructorInitialization
