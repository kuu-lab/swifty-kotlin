namespace ParserProofs

def reshapeSuspendArgIndices (argCount masks : Nat) : List Nat :=
  let dropCount := if masks == 0 then 0 else masks + 1
  let keepCount := argCount - dropCount
  (List.range keepCount) ++ [argCount] ++ (List.range dropCount).map fun i => keepCount + i

theorem reshape_length (argCount masks : Nat) (h : masks = 0 ∨ masks + 1 ≤ argCount) :
    (reshapeSuspendArgIndices argCount masks).length = argCount + 1 := by
  unfold reshapeSuspendArgIndices
  simp only [List.length_append, List.length_range, List.length_map, List.length_cons, List.length_nil]
  split
  · omega
  · rename_i hn
    have hle : masks + 1 ≤ argCount := by
      cases h with
      | inl hz => simp [hz] at hn
      | inr hle => exact hle
    omega

theorem reshape_frame_present (argCount masks : Nat) :
    argCount ∈ reshapeSuspendArgIndices argCount masks := by
  unfold reshapeSuspendArgIndices
  simp [List.mem_append]

end ParserProofs
