import ParserProofs.VirtualCallPlanning

section


set_option warningAsError true

namespace ParserProofs.Runtime.ErasedVirtualReceiverCheckcast

structure Input where
  hasName : UInt8
  isEnum : UInt8
  isInterface : UInt8
  isSynthetic : UInt8
  erasureCoversOwner : UInt8

structure Result where
  needed : UInt8

-- @describe scalar ParserProofs.Runtime.ErasedVirtualReceiverCheckcast.run
def run (input : Input) : Result :=
  ⟨if ErasedVirtualReceiver.needsCheckcast
    (input.hasName != 0) (input.isEnum != 0) (input.isInterface != 0)
    (input.isSynthetic != 0) (input.erasureCoversOwner != 0) then 1 else 0⟩

end ParserProofs.Runtime.ErasedVirtualReceiverCheckcast

namespace ParserProofs.Runtime.ErasedVirtualReceiverErasure

open ParserProofs.ErasedVirtualReceiver

structure Input where
  words : Array UInt64
  rootCount : UInt64
  isIntersection : UInt8

structure Result where
  index : UInt64

/- The root indices precede the four-word node records.
   References are one-based, with zero reserved for a missing bound. -/
private def readNode (words : Array UInt64) (rootCount index : Nat) : Option Node := do
  if index == 0 then none else
    let start := rootCount + (index - 1) * 4
    match ← words[start]? with
    | 0 => some .other
    | 1 => some .nonNullAny
    | kind =>
      if kind > 5 then none else
        let symbol ← words[start + 1]?
        let bound ← words[start + 2]?
        let nullableBound ← words[start + 3]?
        some (.parameter symbol.toNat (kind >= 4) (kind % 2 == 1) bound.toNat nullableBound.toNat)

-- @describe word ParserProofs.Runtime.ErasedVirtualReceiverErasure.run
def run (input : Input) : Result :=
  let rootCount := input.rootCount.toNat
  let nodeWords := input.words.size - rootCount
  if rootCount > input.words.size || nodeWords % 4 != 0 then ⟨0⟩ else
    let receiver := if input.isIntersection != 0 then
      some (.intersection ((input.words.extract 0 rootCount).toList.map UInt64.toNat))
    else if rootCount == 1 then input.words[0]?.map (.single ∘ UInt64.toNat)
    else none
    let index := receiver.bind (erasure (readNode input.words rootCount) (nodeWords / 4))
    ⟨UInt64.ofNat (index.getD 0)⟩

end ParserProofs.Runtime.ErasedVirtualReceiverErasure

end

section

/-
Record-shaped interface method owner selection for the generated scan binding.
Input layout `[keyCount, ownerCount, cells...]` with row-major key rows.
Malformed input reports valid = 0. The selection is emitted one word per key
(owner index, or all-ones for none) in the trailing array.
-/

namespace ParserProofs.Runtime.InterfaceMethodSelection

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  selection : Array UInt64

private def buildRows (keyCount width : Nat) (cells : List UInt64) : List (List UInt64) :=
  match keyCount with
  | 0 => []
  | remaining + 1 =>
    match cells with
    | [] => []
    | _ => cells.take width :: buildRows remaining width (cells.drop width)

-- @describe word ParserProofs.Runtime.InterfaceMethodSelection.run
def run (input : Input) : Result :=
  let values := input.words.toList
  let inputAt := fun index => values.getD index 0
  if input.words.size < 2 then
    ⟨0, #[]⟩
  else
    let keyCount := (inputAt 0).toNat
    let ownerCount := (inputAt 1).toNat
    if input.words.size != 2 + keyCount * ownerCount then
      ⟨0, #[]⟩
    else
      let cells := values.drop 2
      let rows := buildRows keyCount ownerCount cells
      let matrix := rows.map fun row => row.map fun cell => cell != 0
      let selection := ParserProofs.selectOwners matrix
      let encoded := selection.map fun owner =>
        match owner with
        | some index => UInt64.ofNat index
        | none => (18446744073709551615 : UInt64)
      ⟨1, encoded.toArray⟩

end ParserProofs.Runtime.InterfaceMethodSelection

end

section


namespace ParserProofs.Runtime.VirtualCallABI

-- @describe scalar ParserProofs.Runtime.VirtualCallABI.run
def run (input : ParserProofs.VirtualCallABIInput) : ParserProofs.VirtualCallABIDecision :=
  ParserProofs.decideVirtualCallABI input

end ParserProofs.Runtime.VirtualCallABI

end

section


set_option warningAsError true

-- Sections preserve the source modules' local opens.

section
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

-- @describe scalar ParserProofs.Runtime.VirtualDispatchItable.run
def run (input : Input) : Result :=
  ⟨itableRoute input.receiverKind {
    layout := decodeLayout input
    hasSubtypes := input.hasSubtypes
    abstractMember := input.abstractMember
  }⟩

end ParserProofs.Runtime.VirtualDispatchItable
end

section
namespace ParserProofs.Runtime.VirtualDispatchOwner

open VirtualDispatch

structure Input where
  ownerKind : OwnerKind
  memberExtensionProperty : Bool
  unownedExtension : Bool
  privateMember : Bool
  rangeReceiver : Bool
  rangeOwner : Bool
  jobCompletion : Bool
  opaqueCoroutineReceiver : Bool

structure Result where
  route : OwnerRoute

-- @describe scalar ParserProofs.Runtime.VirtualDispatchOwner.run
def run (input : Input) : Result :=
  ⟨ownerRoute input.ownerKind input.memberExtensionProperty {
    unownedExtension := input.unownedExtension
    privateMember := input.privateMember
    rangeReceiver := input.rangeReceiver
    rangeOwner := input.rangeOwner
    jobCompletion := input.jobCompletion
    opaqueCoroutineReceiver := input.opaqueCoroutineReceiver
  }⟩

end ParserProofs.Runtime.VirtualDispatchOwner
end

section
namespace ParserProofs.Runtime.VirtualDispatchVtable

structure Result where
  useVtable : Bool

-- @describe scalar ParserProofs.Runtime.VirtualDispatchVtable.run
def run (input : VirtualDispatch.VtableFacts) : Result :=
  ⟨VirtualDispatch.usesVtable input⟩

end ParserProofs.Runtime.VirtualDispatchVtable
end

section
namespace ParserProofs.Runtime.VirtualFunctionReference

open ParserProofs.VirtualFunctionReference

structure Result where
  plan : Plan

-- @describe scalar ParserProofs.Runtime.VirtualFunctionReference.run
def run (input : Facts) : Result :=
  ⟨plan input⟩

end ParserProofs.Runtime.VirtualFunctionReference
end

end
