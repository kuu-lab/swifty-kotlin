/-
Glance activity-call ABI planning for the generated word binding.
-/
import ParserProofs.GlanceActivityAction

namespace ParserProofs.Runtime.GlanceActivityActionCall

open ParserProofs.GlanceActivityAction

structure CallInput where
  hasTypeArgument : Bool
  isConcreteClass : Bool
  hasParametersArgument : Bool

structure CallResult where
  requiresDiagnostic : Bool
  route : UInt64
  argumentCount : UInt64
  firstArgument : UInt64
  secondArgument : UInt64
  thirdArgument : UInt64
  fourthArgument : UInt64
  mask : UInt64

def routeCode : ActivityCallRoute → UInt64
  | .none => 0
  | .ordinary => 1
  | .default => 2

def slotCode : ActivityArgumentSlot → UInt64
  | .activity => 0
  | .explicitParameters => 1
  | .zeroParameters => 2
  | .defaultMask => 3
  | .zeroMarker => 4

def nthSlot : List ActivityArgumentSlot → Nat → Option ActivityArgumentSlot
  | [], _ => none
  | slot :: _, 0 => some slot
  | _ :: rest, index + 1 => nthSlot rest index

def encodeSlotAt (arguments : List ActivityArgumentSlot) (index : Nat) : UInt64 :=
  match nthSlot arguments index with
  | some slot => slotCode slot
  | none => 255

-- @describe word
def run (input : CallInput) : CallResult :=
  let plan := planActivityCall input.hasTypeArgument input.isConcreteClass input.hasParametersArgument
  { requiresDiagnostic := plan.requiresDiagnostic
    route := routeCode plan.route
    argumentCount := UInt64.ofNat plan.arguments.length
    firstArgument := encodeSlotAt plan.arguments 0
    secondArgument := encodeSlotAt plan.arguments 1
    thirdArgument := encodeSlotAt plan.arguments 2
    fourthArgument := encodeSlotAt plan.arguments 3
    mask := UInt64.ofNat plan.mask }

end ParserProofs.Runtime.GlanceActivityActionCall
