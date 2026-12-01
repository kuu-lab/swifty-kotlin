set_option warningAsError true

namespace ParserProofs.VirtualCallPlan

inductive DispatchSelector where
  | vtable (slot : Nat)
  | itable (interfaceSlot methodSlot : Nat)
  | itableDynamic (interfaceType methodSlot : Nat)
  deriving BEq, DecidableEq, Repr

structure PhysicalCallPlan where
  selector : DispatchSelector
  argumentPositions : List Nat
  thrownChannelPosition : Option Nat

def physicalPositions : Nat → List Nat
  | 0 => []
  | n + 1 => 0 :: (physicalPositions n).map Nat.succ

def plan (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool) : PhysicalCallPlan :=
  { selector,
    argumentPositions := physicalPositions argumentCount,
    thrownChannelPosition := if appendThrownChannel then some argumentCount else none }

theorem physical_positions_length : (count : Nat) → (physicalPositions count).length = count
  | 0 => rfl
  | n + 1 => by simp [physicalPositions, physical_positions_length n]

theorem selector_is_input (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool) :
    (plan argumentCount selector appendThrownChannel).selector = selector := rfl

theorem receiver_is_first (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool)
    (h : 0 < argumentCount) :
    (plan argumentCount selector appendThrownChannel).argumentPositions.head? = some 0 := by
  cases argumentCount with
  | zero => contradiction
  | succ _ => rfl

theorem argument_positions_are_physical_order (argumentCount : Nat) (selector : DispatchSelector) (appendThrownChannel : Bool) :
    (plan argumentCount selector appendThrownChannel).argumentPositions = physicalPositions argumentCount := rfl

theorem thrown_channel_follows_arguments (argumentCount : Nat) (selector : DispatchSelector) :
    (plan argumentCount selector true).thrownChannelPosition = some argumentCount := rfl

theorem no_thrown_channel_when_not_appended (argumentCount : Nat) (selector : DispatchSelector) :
    (plan argumentCount selector false).thrownChannelPosition = none := rfl

end ParserProofs.VirtualCallPlan
