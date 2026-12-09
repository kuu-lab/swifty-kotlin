/-
Record-shaped virtual-call dispatch planning for the generated scan binding.
Input is the five fixed words `[argumentCount, selectorKind, slot0, slot1,
appendThrown]`; the trailing array reproduces the original
`[count, kind, slot0, slot1, thrownChannel, positions...]` encoding.
Malformed input reports valid = 0.
-/
import ParserProofs.VirtualCallPlan

namespace ParserProofs.Runtime.VirtualCallPlan

open ParserProofs.VirtualCallPlan

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def selectorOf (kind slot0 slot1 : UInt64) : Option DispatchSelector :=
  if kind == 0 then
    some (.vtable slot0.toNat)
  else if kind == 1 then
    some (.itable slot0.toNat slot1.toNat)
  else if kind == 2 then
    some (.itableDynamic slot0.toNat slot1.toNat)
  else
    none

private def selectorKind : DispatchSelector → UInt64
  | .vtable _ => 0
  | .itable _ _ => 1
  | .itableDynamic _ _ => 2

private def selectorSlot0 : DispatchSelector → UInt64
  | .vtable slot => UInt64.ofNat slot
  | .itable interfaceSlot _ => UInt64.ofNat interfaceSlot
  | .itableDynamic interfaceType _ => UInt64.ofNat interfaceType

private def selectorSlot1 : DispatchSelector → UInt64
  | .vtable _ => 0
  | .itable _ methodSlot => UInt64.ofNat methodSlot
  | .itableDynamic _ methodSlot => UInt64.ofNat methodSlot

private def encodeThrownChannelPosition : Option Nat → UInt64
  | none => 0
  | some position => UInt64.ofNat (position + 1)

-- @describe word
def run (input : Input) : Result :=
  if input.words.size != 5 then ⟨0, #[]⟩
  else
    let argumentCount := input.words.getD 0 0
    let kind := input.words.getD 1 0
    let slot0 := input.words.getD 2 0
    let slot1 := input.words.getD 3 0
    let appendThrown := input.words.getD 4 0 != 0
    match selectorOf kind slot0 slot1 with
    | none => ⟨0, #[]⟩
    | some selector =>
      let plan := ParserProofs.VirtualCallPlan.plan argumentCount.toNat selector appendThrown
      let positions := plan.argumentPositions.map UInt64.ofNat
      ⟨1, (([
        UInt64.ofNat plan.argumentPositions.length,
        selectorKind plan.selector,
        selectorSlot0 plan.selector,
        selectorSlot1 plan.selector,
        encodeThrownChannelPosition plan.thrownChannelPosition
      ] ++ positions) : List UInt64).toArray⟩

end ParserProofs.Runtime.VirtualCallPlan
