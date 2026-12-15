import ParserProofs.BuilderReceiverConstraints

namespace ParserProofs.Runtime.BuilderReceiverSession

structure Input where
  finalized : UInt8
  memberExtension : UInt8
  classParameters : UInt64

structure Result where
  isOpen : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if BuilderReceiverConstraints.sessionIsOpen (input.finalized == 1)
    (input.memberExtension == 1) input.classParameters then 1 else 0⟩

end ParserProofs.Runtime.BuilderReceiverSession
