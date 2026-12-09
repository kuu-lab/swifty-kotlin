namespace ParserProofs.JVMEnumEntryInitialization

structure EntryPlan where
  constructor : UInt64
  usesEntryClass : Bool
  deriving DecidableEq

def plan (enumOwner entryName : UInt64) (bodyOwner bodyName bound primary : Option UInt64)
    (declared : Array UInt64) : Option EntryPlan := do
  let constructor ← bound.orElse (fun _ => primary)
  if declared.contains constructor then
    some ⟨constructor, bodyOwner == some enumOwner && bodyName == some entryName⟩
  else
    none

def needsDefaultArguments (masks : Array UInt32) : Bool :=
  masks.any (· != 0)

theorem boundConstructor {owner name bound : UInt64} {bodyOwner bodyName primary : Option UInt64}
    {declared : Array UInt64} (declaredHere : declared.contains bound = true) :
    plan owner name bodyOwner bodyName (some bound) primary declared =
      some ⟨bound, bodyOwner == some owner && bodyName == some name⟩ := by
  have membership : bound ∈ declared := by simpa using declaredHere
  simp [plan, Option.orElse, membership]

theorem foreignBindingDoesNotFallBack {owner name bound : UInt64} {bodyOwner bodyName primary : Option UInt64}
    {declared : Array UInt64} (foreign : declared.contains bound = false) :
    plan owner name bodyOwner bodyName (some bound) primary declared = none := by
  have membership : bound ∉ declared := by simpa using foreign
  simp [plan, Option.orElse, membership]

theorem primaryFallback {owner name primary : UInt64} {bodyOwner bodyName : Option UInt64}
    {declared : Array UInt64} (declaredHere : declared.contains primary = true) :
    plan owner name bodyOwner bodyName none (some primary) declared =
      some ⟨primary, bodyOwner == some owner && bodyName == some name⟩ := by
  have membership : primary ∈ declared := by simpa using declaredHere
  simp [plan, Option.orElse, membership]

theorem defaultsExactlyWhenMaskIsNonzero (masks : Array UInt32) :
    needsDefaultArguments masks = true ↔ ∃ mask ∈ masks, mask ≠ 0 := by
  rw [needsDefaultArguments, Array.any_eq_true]
  constructor
  · rintro ⟨i, h, nonzero⟩
    exact ⟨masks[i], Array.getElem_mem h, by simpa using nonzero⟩
  · rintro ⟨mask, membership, nonzero⟩
    obtain ⟨i, h, rfl⟩ := Array.mem_iff_getElem.mp membership
    exact ⟨i, h, by simpa using nonzero⟩

end ParserProofs.JVMEnumEntryInitialization
