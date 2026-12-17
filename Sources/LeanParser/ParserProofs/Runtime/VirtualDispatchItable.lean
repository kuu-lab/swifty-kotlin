import ParserProofs.VirtualDispatchToFunction

namespace ParserProofs.Runtime.VirtualDispatchItable

open VirtualDispatch

structure Input where
  receiverKind : InterfaceReceiver
  layoutStatus : UInt8
  hasSubtypes : Bool
  abstractMember : Bool
  synthetic : Bool
  hasInterfaceSlot : Bool

structure Result where
  route : ItableRoute

def decodeLayout (input : Input) : ReceiverLayout :=
  match input.layoutStatus with
  | 0 => .unqueried
  | 2 => .available input.synthetic input.hasInterfaceSlot
  | _ => .missing

-- @describe scalar
def run (input : Input) : Result :=
  ⟨itableRoute input.receiverKind {
    layout := decodeLayout input
    hasSubtypes := input.hasSubtypes
    abstractMember := input.abstractMember
  }⟩

end ParserProofs.Runtime.VirtualDispatchItable
