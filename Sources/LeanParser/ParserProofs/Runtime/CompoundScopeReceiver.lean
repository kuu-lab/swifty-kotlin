import ParserProofs.CompoundAssignmentScope

namespace ParserProofs.Runtime.CompoundScopeReceiver

open ParserProofs.CompoundAssignmentScope

structure Input where
  blocked : UInt8
  nullable : UInt8
  alreadyRemembered : UInt8

structure Result where
  action : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨match receiverAction (input.blocked != 0) (input.nullable != 0) (input.alreadyRemembered != 0) with
   | .skip => 0
   | .blocked => 1
   | .rememberNullable => 2
   | .select => 3⟩

end ParserProofs.Runtime.CompoundScopeReceiver
