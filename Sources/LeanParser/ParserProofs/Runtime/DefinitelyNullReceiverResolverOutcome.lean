/- Typed record for mapping the resolver result of the definitely-null
receiver probe. Swift extracts the two semantic facts; Lean owns the
unsafe-call versus ordinary-fallback decision. -/
import ParserProofs.DefinitelyNullReceiverMemberProbe

namespace ParserProofs.Runtime.DefinitelyNullReceiverResolverOutcome

open ParserProofs.DefinitelyNullReceiverMemberProbe

structure Input where
  chosenCallee : Bool
  ambiguousOverloadDiagnostic : Bool

structure Result where
  outcome : UInt64

-- @describe word
def run (input : Input) : Result :=
  ⟨resolverOutcomeToUInt64 (resolverOutcome input.chosenCallee input.ambiguousOverloadDiagnostic)⟩

end ParserProofs.Runtime.DefinitelyNullReceiverResolverOutcome
