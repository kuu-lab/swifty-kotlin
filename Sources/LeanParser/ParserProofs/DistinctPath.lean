import Std.Data.HashSet.Lemmas

namespace ParserProofs.DistinctPath

private theorem distinctIDsBound (ids : List UInt32) (distinct : ids.Nodup) :
    ids.length ≤ UInt32.size := by
  have subset : ids.map UInt32.toNat ⊆ List.range UInt32.size := by
    intro n present
    obtain ⟨id, _, equal⟩ := List.mem_map.mp present
    subst n
    exact List.mem_range.mpr (UInt32.toNat_lt_size id)
  have mapped : (ids.map UInt32.toNat).Nodup :=
    List.Pairwise.map UInt32.toNat (fun _ _ ne eq => ne (UInt32.toNat_inj.mp eq)) distinct
  simpa using mapped.length_le_of_subset subset

abbrev DistinctPath := { ids : List UInt32 // ids.Nodup }

@[inline] def emptyPath : DistinctPath := ⟨[], by simp⟩

@[inline] def extendPath (path : DistinctPath) (id : UInt32) (fresh : id ∉ path.val) :
    DistinctPath := ⟨id :: path.val, List.nodup_cons.mpr ⟨fresh, path.property⟩⟩

theorem extendPathDecreases (path : DistinctPath) (id : UInt32)
    (fresh : id ∉ path.val) :
    UInt32.size - (extendPath path id fresh).val.length < UInt32.size - path.val.length := by
  have bound := distinctIDsBound (id :: path.val) (List.nodup_cons.mpr ⟨fresh, path.property⟩)
  simp only [List.length_cons] at bound
  simp only [extendPath, List.length_cons]
  omega

end ParserProofs.DistinctPath
