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

-- The proof-level fold lets the examples rewrite finite set membership without unfolding the hash table.
private theorem tower_fold (errorType : UInt64)
    (thisReceiver implicitReceiver : Option ReceiverSource)
    (implicitStack outerReceivers : List ReceiverSource) :
    tower errorType thisReceiver implicitReceiver implicitStack outerReceivers =
      let sources := thisReceiver.toList ++ implicitReceiver.toList ++
        implicitStack.reverse ++ outerReceivers.reverse
      (sources.foldl (fun (state : Std.HashSet UInt64 × Array Nat) source =>
        if source.type == errorType || state.1.contains source.type then state
        else
          let seen := state.1.insert source.type
          let offsets := state.2.push source.offset
          source.companionType.elim (seen, offsets) (fun companion =>
            if seen.contains companion then (seen, offsets)
            else (seen.insert companion, offsets.push (source.offset + 1)))) (∅, #[])).2 := by
  have branch (state : Std.HashSet UInt64 × Array Nat) (source : ReceiverSource) :
      (if source.type == errorType || state.1.contains source.type then
        (pure (.yield (state.1, state.2)) : Id (ForInStep (Std.HashSet UInt64 × Array Nat)))
      else
        match source.companionType with
        | some companion =>
          if (state.1.insert source.type).contains companion then
            pure (.yield (state.1.insert source.type, state.2.push source.offset))
          else pure (.yield ((state.1.insert source.type).insert companion,
            (state.2.push source.offset).push (source.offset + 1)))
        | _ => pure (.yield (state.1.insert source.type, state.2.push source.offset))) =
      pure (.yield (if source.type == errorType || state.1.contains source.type then state
        else
          let seen := state.1.insert source.type
          let offsets := state.2.push source.offset
          source.companionType.elim (seen, offsets) (fun companion =>
            if seen.contains companion then (seen, offsets)
            else (seen.insert companion, offsets.push (source.offset + 1))))) := by
    split
    · rfl
    · cases source.companionType with
      | none => rfl
      | some companion =>
        change (if (state.1.insert source.type).contains companion then _ else _) =
          (pure (ForInStep.yield (if (state.1.insert source.type).contains companion then _ else _)) : Id (ForInStep (Std.HashSet UInt64 × Array Nat)))
        split <;> rfl
  unfold tower
  rw [show (fun source state => _) = (fun source state => pure (ForInStep.yield _)) from
    funext fun source => funext fun state => branch state source]
  simp only [List.forIn_pure_yield_eq_foldl]
  rfl

theorem tower_source_order_instance :
    tower 0 (some ⟨0, 10, some 11⟩) (some ⟨2, 20, some 21⟩)
      [⟨4, 30, none⟩, ⟨6, 40, some 41⟩]
      [⟨8, 50, none⟩, ⟨10, 60, some 61⟩] =
      #[0, 1, 2, 3, 6, 7, 4, 10, 11, 8] := by
  simp [tower_fold, Std.HashSet.mem_insert]

theorem tower_deduplicates_types_and_skips_rejected_sources_instance :
    tower 0 (some ⟨0, 10, some 11⟩) (some ⟨2, 10, some 12⟩)
      [⟨4, 11, some 13⟩, ⟨6, 0, some 14⟩]
      [⟨8, 20, some 21⟩, ⟨10, 30, some 11⟩] =
      #[0, 1, 10, 8, 9] := by
  simp [tower_fold, Std.HashSet.mem_insert]

end ParserProofs.ConstructorThisReceivers
