/- Typed record for the second definitely-null receiver pre-lookup gate. Swift
queries the receiver's declared type only after the nullness gate permits it,
then returns that Boolean fact here for the final member-lookup decision. -/
import ParserProofs.DefinitelyNullReceiverMemberProbe

namespace ParserProofs.Runtime.DefinitelyNullReceiverPreLookup

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  hasDeclaredType : Bool

structure Result where
  action : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨preLookupActionToUInt64 (declaredTypeGate input.hasDeclaredType)⟩

end ParserProofs.Runtime.DefinitelyNullReceiverPreLookup
