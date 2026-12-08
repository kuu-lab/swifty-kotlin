import ParserProofs.ProtectedAccess

namespace ParserProofs.Runtime.ProtectedAccessDecision

open ParserProofs.ProtectedAccess

structure Input where
  facts : Array UInt64
  declaringOwner : UInt64
  companionContainer : UInt64
  ownerIsCompanion : Bool
  jvmStatic : Bool
  isClasspathStub : Bool
  receiverIsExplicit : Bool
  hasReceiverClass : Bool
  enclosingClass : UInt64
  receiverClass : UInt64

structure Result where
  accessible : Bool

-- @describe word
def run (input : Input) : Result :=
  ⟨protectedAccess input.facts input.declaringOwner input.companionContainer
    input.ownerIsCompanion input.jvmStatic input.isClasspathStub input.receiverIsExplicit
    input.hasReceiverClass input.enclosingClass input.receiverClass⟩

end ParserProofs.Runtime.ProtectedAccessDecision
