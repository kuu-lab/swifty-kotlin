namespace ParserProofs

def cleanupIndices (scopes : List Bool) (cutoff : Nat) : List Nat :=
  (List.range scopes.length).filter fun i =>
    decide (i ≥ cutoff) && scopes.getD i true == false

theorem cleanup_index_in_range (scopes : List Bool) (cutoff index : Nat)
    (h : index ∈ cleanupIndices scopes cutoff) :
    index < scopes.length := by
  simp [cleanupIndices, List.mem_filter] at h
  exact h.1

theorem cleanup_index_after_destination (scopes : List Bool) (cutoff index : Nat)
    (h : index ∈ cleanupIndices scopes cutoff) :
    index ≥ cutoff := by
  simp [cleanupIndices, List.mem_filter] at h
  exact h.2.1

theorem cleanup_index_is_nonfunction (scopes : List Bool) (cutoff index : Nat)
    (h : index ∈ cleanupIndices scopes cutoff) :
    scopes.getD index true = false := by
  simp [cleanupIndices, List.mem_filter] at h
  exact h.2.2

theorem cleanup_indices_nodup (scopes : List Bool) (cutoff : Nat) :
    (cleanupIndices scopes cutoff).Nodup := by
  exact List.Nodup.sublist List.filter_sublist (List.nodup_range : (List.range scopes.length).Nodup)

theorem cleanup_indices_covers_all_exited (scopes : List Bool) (cutoff index : Nat)
    (hrange : index < scopes.length) (hafter : index ≥ cutoff)
    (hnonfn : scopes.getD index true = false) :
    index ∈ cleanupIndices scopes cutoff := by
  simp only [cleanupIndices, List.mem_filter, List.mem_range, decide_eq_true_eq,
    Bool.and_eq_true, beq_iff_eq]
  exact ⟨hrange, hafter, hnonfn⟩

end ParserProofs
