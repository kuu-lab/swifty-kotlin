import ParserProofs.BuilderReceiverConstraints

namespace ParserProofs.Runtime.BuilderReceiverSession

structure Input where
  finalized : Bool
  memberExtension : Bool
  classParameters : UInt64

structure Result where
  isOpen : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨BuilderReceiverConstraints.sessionIsOpen input.finalized
    input.memberExtension input.classParameters⟩

end ParserProofs.Runtime.BuilderReceiverSession
