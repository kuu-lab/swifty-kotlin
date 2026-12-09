/- Typed record for the first definitely-null receiver gate. It uses only the
safe-call and `Nothing?` receiver facts available before declaration lookup;
the action numeric encoding is owned by
ParserProofs.DefinitelyNullReceiverMemberProbe. -/
import ParserProofs.DefinitelyNullReceiverMemberProbe

namespace ParserProofs.Runtime.DefinitelyNullReceiverNullnessGate

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  safeCall : Bool
  lookupReceiverIsNullableNothing : Bool

structure Result where
  action : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨nullnessGateActionToUInt64 (nullnessGate
    input.safeCall input.lookupReceiverIsNullableNothing)⟩

end ParserProofs.Runtime.DefinitelyNullReceiverNullnessGate
