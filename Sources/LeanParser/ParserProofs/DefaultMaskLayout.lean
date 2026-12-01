namespace ParserProofs

def maskWordCount (paramCount : Nat) : Nat := (paramCount + 31) / 32

def maskBitOf (index : Nat) : Nat × Nat := (index / 32, index % 32)

theorem mask_bit_injective (i j : Nat) (h : maskBitOf i = maskBitOf j) : i = j := by
  unfold maskBitOf at h
  simp at h
  have hi : i = 32 * (i / 32) + i % 32 := (Nat.div_add_mod i 32).symm
  have hj : j = 32 * (j / 32) + j % 32 := (Nat.div_add_mod j 32).symm
  omega

theorem mask_word_in_range (index : Nat) : (maskBitOf index).1 ≤ maskWordCount (index + 1) := by
  unfold maskBitOf maskWordCount
  simp
  omega

theorem mask_bit_width (index : Nat) : (maskBitOf index).2 < 32 := by
  unfold maskBitOf
  simp
  exact Nat.mod_lt index (by omega)


theorem mask_word_strictly_in_range (index paramCount : Nat) (h : index < paramCount) :
    (maskBitOf index).1 < maskWordCount paramCount := by
  unfold maskBitOf maskWordCount
  simp
  omega

end ParserProofs
