set_option warningAsError true

namespace ParserProofs.BlockNormalization

inductive InstructionKind where
  | beginBlock | endBlock | returnUnit | returnValue | other
deriving DecidableEq, Repr

def isBlock : InstructionKind → Bool
  | .beginBlock | .endBlock => true
  | _ => false

def isReturn : InstructionKind → Bool
  | .returnUnit | .returnValue => true
  | _ => false

def terminates (xs : List InstructionKind) : Bool :=
  match xs.getLast? with
  | some instruction => isReturn instruction
  | none => false

def kept (xs : List InstructionKind) : List InstructionKind :=
  xs.filter (fun instruction => !isBlock instruction)

def normalize (xs : List InstructionKind) : List InstructionKind :=
  let result := kept xs
  if terminates result then result else result ++ [.returnUnit]


def indexedKept (xs : List InstructionKind) : List (InstructionKind × Nat) :=
  xs.zipIdx.filter (fun pair => !isBlock pair.1)

def plannedEntries (xs : List InstructionKind) : List Nat :=
  (indexedKept xs).map (fun pair => pair.2 + 1)

def outputEntries (xs : List InstructionKind) : List Nat :=
  if terminates (kept xs) then plannedEntries xs else plannedEntries xs ++ [0]

def instructionAtEntry (xs : List InstructionKind) (entry : Nat) : InstructionKind :=
  if entry = 0 then .returnUnit else (xs[entry - 1]?).getD .other

def applyEntries (xs : List InstructionKind) (entries : List Nat) : List InstructionKind :=
  entries.map (instructionAtEntry xs)

theorem apply_indexed_entries (xs : List InstructionKind) (pairs : List (InstructionKind × Nat))
    (valid : ∀ pair ∈ pairs, xs[pair.2]? = some pair.1) :
    pairs.map (fun pair => instructionAtEntry xs (pair.2 + 1)) = pairs.map Prod.fst := by
  induction pairs with
  | nil => rfl
  | cons pair rest ih =>
    have headLookup := valid pair (by simp)
    have positive : pair.2 + 1 ≠ 0 := by omega
    have tailValid : ∀ q ∈ rest, xs[q.2]? = some q.1 := by
      intro q member
      exact valid q (by simp [member])
    simp only [List.map_cons]
    rw [ih tailValid]
    simp [instructionAtEntry, positive, headLookup]


theorem zipIdx_filtered_fst (xs : List InstructionKind) :
    (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map Prod.fst = kept xs := by
  unfold kept
  change (xs.zipIdx.filter ((fun instruction => !isBlock instruction) ∘ Prod.fst)).map Prod.fst = xs.filter (fun instruction => !isBlock instruction)
  rw [← List.filter_map]
  simp

theorem apply_planned_entries_eq_kept (xs : List InstructionKind) :
    applyEntries xs (plannedEntries xs) = kept xs := by
  unfold applyEntries plannedEntries indexedKept kept
  rw [List.map_map]
  change (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map (fun pair => instructionAtEntry xs (pair.2 + 1)) = xs.filter (fun instruction => !isBlock instruction)
  have applied :
      (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map (fun pair => instructionAtEntry xs (pair.2 + 1)) =
        (xs.zipIdx.filter (fun pair => !isBlock pair.1)).map Prod.fst := by
    apply apply_indexed_entries
    intro pair member
    have inZip := (List.mem_filter.mp member).1
    exact List.mk_mem_zipIdx_iff_getElem?.mp inZip
  exact applied.trans (zipIdx_filtered_fst xs)

theorem apply_output_entries_eq_normalize (xs : List InstructionKind) :
    applyEntries xs (outputEntries xs) = normalize xs := by
  unfold outputEntries normalize
  by_cases terminal : terminates (kept xs)
  · simp [terminal, apply_planned_entries_eq_kept]
  · simp [terminal]
    unfold applyEntries
    rw [List.map_append]
    have keptEquality := apply_planned_entries_eq_kept xs
    unfold applyEntries at keptEquality
    rw [keptEquality]
    simp [instructionAtEntry]

theorem kept_no_blocks (xs : List InstructionKind) :
    ∀ instruction ∈ kept xs, isBlock instruction = false := by
  intro instruction member
  have h := List.mem_filter.mp member
  simpa [Bool.not_eq_true'] using h.2


theorem kept_preserves_instruction_order (xs : List InstructionKind) :
    List.Sublist (kept xs) xs := by
  exact List.filter_sublist

theorem normalize_no_blocks (xs : List InstructionKind) :
    ∀ instruction ∈ normalize xs, isBlock instruction = false := by
  intro instruction member
  unfold normalize at member
  by_cases terminal : terminates (kept xs)
  · simp [terminal] at member
    exact kept_no_blocks xs instruction member
  · simp [terminal] at member
    cases member with
    | inl keptMember => exact kept_no_blocks xs instruction keptMember
    | inr appended =>
      simp at appended
      simp [appended, isBlock]

theorem normalize_terminates (xs : List InstructionKind) :
    terminates (normalize xs) = true := by
  unfold normalize
  by_cases terminal : terminates (kept xs) = true
  · rw [if_pos terminal]
    exact terminal
  · rw [if_neg terminal]
    unfold terminates
    rw [List.getLast?_append]
    simp [isReturn]

theorem kept_normalize (xs : List InstructionKind) :
    kept (normalize xs) = normalize xs := by
  apply List.filter_eq_self.mpr
  intro instruction member
  have noBlock := normalize_no_blocks xs instruction member
  simp [noBlock]

theorem normalize_idempotent (xs : List InstructionKind) :
    normalize (normalize xs) = normalize xs := by
  show (let result := kept (normalize xs)
        if terminates result then result else result ++ [.returnUnit]) = normalize xs
  rw [kept_normalize]
  have terminal := normalize_terminates xs
  simp [terminal]

end ParserProofs.BlockNormalization
