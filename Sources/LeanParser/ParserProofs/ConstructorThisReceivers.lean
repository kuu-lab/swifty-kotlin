import Std.Data.HashSet
import Init.Data.List.Find

namespace ParserProofs.ConstructorThisReceivers

structure ReceiverSource where
  offset : Nat
  type : UInt64
  companionType : Option UInt64 := none

def tower (errorType : UInt64) (thisReceiver implicitReceiver : Option ReceiverSource)
    (implicitStack outerReceivers : List ReceiverSource) : Array Nat := Id.run do
  let sources := thisReceiver.toList ++ implicitReceiver.toList ++
    implicitStack.reverse ++ outerReceivers.reverse
  let mut seen : Std.HashSet UInt64 := {}
  let mut offsets := #[]
  for source in sources do
    if source.type == errorType || seen.contains source.type then
      continue
    seen := seen.insert source.type
    offsets := offsets.push source.offset
    if let some companion := source.companionType then
      unless seen.contains companion do
        seen := seen.insert companion
        offsets := offsets.push (source.offset + 1)
  return offsets

def firstCompatible (compatibility : List UInt8) : Option Nat :=
  compatibility.findIdx? (· != 0)

theorem firstCompatible_earliest (compatibility : List UInt8) (index : Nat) :
    firstCompatible compatibility = some index ↔
      ∃ h : index < compatibility.length,
        compatibility[index] ≠ 0 ∧
        ∀ earlier (before : earlier < index),
          compatibility[earlier]'(Nat.lt_trans before h) = 0 := by
  simpa [firstCompatible] using
    (List.findIdx?_eq_some_iff_getElem (xs := compatibility) (p := (· != 0)) (i := index))

theorem tower_source_order_instance :
    tower 0 (some ⟨0, 10, some 11⟩) (some ⟨2, 20, some 21⟩)
      [⟨4, 30, none⟩, ⟨6, 40, some 41⟩]
      [⟨8, 50, none⟩, ⟨10, 60, some 61⟩] =
      #[0, 1, 2, 3, 6, 7, 4, 10, 11, 8] := by native_decide

theorem tower_deduplicates_types_and_skips_rejected_sources_instance :
    tower 0 (some ⟨0, 10, some 11⟩) (some ⟨2, 10, some 12⟩)
      [⟨4, 11, some 13⟩, ⟨6, 0, some 14⟩]
      [⟨8, 20, some 21⟩, ⟨10, 30, some 11⟩] =
      #[0, 1, 10, 8, 9] := by native_decide

end ParserProofs.ConstructorThisReceivers
