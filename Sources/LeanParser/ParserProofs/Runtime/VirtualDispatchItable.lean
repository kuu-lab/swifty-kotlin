import ParserProofs.VirtualDispatch

namespace ParserProofs.Runtime.VirtualDispatchItable

open VirtualDispatch

structure Input where
  receiverKind : UInt8
  layoutStatus : UInt8
  hasSubtypes : UInt8
  abstractMember : UInt8
  synthetic : UInt8
  hasInterfaceSlot : UInt8

structure Result where
  route : UInt8

def decodeReceiver : UInt8 → InterfaceReceiver
  | 1 => .nominalClass
  | 2 => .interfaceOrTypeParam
  | 3 => .matchingIntersection
  | _ => .unsupported

def decodeLayout (input : Input) : ReceiverLayout :=
  match input.layoutStatus with
  | 0 => .unqueried
  | 2 => .available (input.synthetic != 0) (input.hasInterfaceSlot != 0)
  | _ => .missing

-- @describe scalar
def run (input : Input) : Result :=
  match itableRoute (decodeReceiver input.receiverKind) {
    layout := decodeLayout input
    hasSubtypes := input.hasSubtypes != 0
    abstractMember := input.abstractMember != 0
  } with
  | .direct => ⟨0⟩
  | .registeredSlot => ⟨1⟩
  | .zeroSlot => ⟨2⟩
  | .dynamic => ⟨3⟩
  | .receiverLayout => ⟨4⟩

end ParserProofs.Runtime.VirtualDispatchItable
