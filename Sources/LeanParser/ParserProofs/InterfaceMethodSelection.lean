namespace ParserProofs

def firstTrueFrom (row : List Bool) (start : Nat) : Option Nat :=
  match row with
  | [] => none
  | true :: _ => some start
  | false :: rest => firstTrueFrom rest (start + 1)

def firstTrueIndex (row : List Bool) : Option Nat := firstTrueFrom row 0

theorem firstTrueFrom_ge_start (row : List Bool) (start o : Nat)
    (h : firstTrueFrom row start = some o) : o ≥ start := by
  induction row generalizing start with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      exact Nat.le_refl start
    | false =>
      simp [firstTrueFrom] at h
      have := ih (start + 1) h
      omega

theorem firstTrueFrom_valid (row : List Bool) (start o : Nat)
    (h : firstTrueFrom row start = some o) :
    row.getD (o - start) false = true := by
  induction row generalizing start with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      simp
    | false =>
      simp [firstTrueFrom] at h
      have hge := firstTrueFrom_ge_start rest (start + 1) o h
      have hminus : o - start = (o - (start + 1)) + 1 := by omega
      rw [hminus, List.getD_cons_succ]
      exact ih (start + 1) h

theorem firstTrueFrom_prior (row : List Bool) (start o j : Nat)
    (h : firstTrueFrom row start = some o) (hj : j < o - start) :
    row.getD j false = false := by
  induction row generalizing start j with
  | nil => simp [firstTrueFrom] at h
  | cons head rest ih =>
    cases head with
    | true =>
      simp [firstTrueFrom] at h
      subst h
      simp at hj
    | false =>
      simp [firstTrueFrom] at h
      have hge := firstTrueFrom_ge_start rest (start + 1) o h
      cases j with
      | zero => simp
      | succ m =>
        have hminus : o - start = (o - (start + 1)) + 1 := by omega
        rw [List.getD_cons_succ]
        exact ih (start + 1) m h (by omega)

theorem firstTrueFrom_some_of_exists (row : List Bool) (start : Nat)
    (hsome : ∃ k, row.getD k false = true) :
    (firstTrueFrom row start).isSome := by
  induction row generalizing start with
  | nil =>
    obtain ⟨k, hk⟩ := hsome
    simp at hk
  | cons head rest ih =>
    cases head with
    | true => simp [firstTrueFrom]
    | false =>
      have hrest : ∃ k, rest.getD k false = true := by
        obtain ⟨k, hk⟩ := hsome
        cases k with
        | zero => simp at hk
        | succ m =>
          refine ⟨m, ?_⟩
          rw [List.getD_cons_succ] at hk
          exact hk
      simp [firstTrueFrom]
      exact ih (start + 1) hrest

def selectOwners (matrix : List (List Bool)) : List (Option Nat) :=
  matrix.map firstTrueIndex

theorem firstTrueIndex_valid (row : List Bool) (o : Nat)
    (h : firstTrueIndex row = some o) : row.getD o false = true := by
  have hv := firstTrueFrom_valid row 0 o h
  simpa [firstTrueIndex] using hv

theorem firstTrueIndex_prior (row : List Bool) (o j : Nat)
    (h : firstTrueIndex row = some o) (hj : j < o) :
    row.getD j false = false := by
  have hp := firstTrueFrom_prior row 0 o j h (by simp [firstTrueIndex] at h; omega)
  simpa using hp

theorem firstTrueIndex_some_of_exists (row : List Bool)
    (hsome : ∃ k, row.getD k false = true) :
    (firstTrueIndex row).isSome :=
  firstTrueFrom_some_of_exists row 0 hsome

end ParserProofs
