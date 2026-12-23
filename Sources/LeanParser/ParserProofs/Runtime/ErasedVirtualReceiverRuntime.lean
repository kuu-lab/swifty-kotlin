import ParserProofs.ErasedVirtualReceiver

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
