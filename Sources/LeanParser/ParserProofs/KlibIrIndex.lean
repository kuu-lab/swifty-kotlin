namespace ParserProofs.KlibIrIndex

inductive IndexError where
  | invalidSize (size : Int)
  | incompleteSizeHeader
  | truncatedPayload
  deriving DecidableEq, Repr

private def scanSizes (chunkSize : Nat) (sizes : List Int) (offset : Nat)
    (reversedOffsets : List Nat) : Except IndexError (List Nat × Nat) :=
  match sizes with
  | [] => .ok (reversedOffsets, offset)
  | size :: rest =>
    let next := offset + size.toNat
    if size < 0 ∨ chunkSize < next then .error (.invalidSize size)
    else scanSizes chunkSize rest next (next :: reversedOffsets)

/-- `headerSize = none` means that decoding failed after the supplied prefix.
    Check the prefix first to preserve the first error in the size stream. -/
def offsets (chunkSize : Nat) (headerSize : Option Nat) (sizes : List Int) :
    Except IndexError (List Nat) := do
  let (reversedOffsets, payloadSize) ← scanSizes chunkSize sizes 0 [0]
  let some headerSize := headerSize | throw .incompleteSizeHeader
  if headerSize + payloadSize ≤ chunkSize then
    return reversedOffsets.reverse.map (headerSize + ·)
  else
    throw .truncatedPayload

private theorem scanSizes_properties {chunkSize sizes offset reversedOffsets result payloadSize}
    (bounded : ∀ value ∈ reversedOffsets, value ≤ offset)
    (ordered : reversedOffsets.Pairwise (· ≥ ·))
    (success : scanSizes chunkSize sizes offset reversedOffsets = .ok (result, payloadSize)) :
    (∀ value ∈ result, value ≤ payloadSize) ∧ result.Pairwise (· ≥ ·) ∧
      payloadSize = offset + (sizes.map Int.toNat).sum ∧
      result.length = reversedOffsets.length + sizes.length := by
  induction sizes generalizing offset reversedOffsets with
  | nil =>
    simp only [scanSizes, Except.ok.injEq, Prod.mk.injEq] at success
    obtain ⟨rfl, rfl⟩ := success
    simpa using And.intro bounded ordered
  | cons size rest ih =>
    rw [scanSizes] at success
    split at success
    · contradiction
    · have nextBound : ∀ value ∈ (offset + size.toNat) :: reversedOffsets,
          value ≤ offset + size.toNat := by
        intro value member
        rcases List.mem_cons.mp member with rfl | member
        · exact Nat.le_refl _
        · exact Nat.le_trans (bounded value member) (Nat.le_add_right _ _)
      have nextOrder : ((offset + size.toNat) :: reversedOffsets).Pairwise (· ≥ ·) :=
        List.pairwise_cons.mpr ⟨fun value member => nextBound value (List.mem_cons_of_mem _ member), ordered⟩
      obtain ⟨resultBound, resultOrder, payload, length⟩ := ih nextBound nextOrder success
      exact ⟨resultBound, resultOrder, by simpa [Nat.add_assoc] using payload,
        by simp only [List.length_cons] at length ⊢; omega⟩

private theorem scanSizes_complete {chunkSize sizes offset reversedOffsets}
    (nonnegative : ∀ size ∈ sizes, 0 ≤ size)
    (fits : offset + (sizes.map Int.toNat).sum ≤ chunkSize) :
    ∃ result, scanSizes chunkSize sizes offset reversedOffsets =
      .ok (result, offset + (sizes.map Int.toNat).sum) := by
  induction sizes generalizing offset reversedOffsets with
  | nil => exact ⟨reversedOffsets, by simp [scanSizes]⟩
  | cons size rest ih =>
    simp only [List.map_cons, List.sum_cons, ← Nat.add_assoc] at fits ⊢
    have nonnegativeSize := nonnegative size (List.mem_cons_self ..)
    have nextFits : offset + size.toNat ≤ chunkSize := by omega
    have restNonnegative : ∀ value ∈ rest, 0 ≤ value := fun value member =>
      nonnegative value (List.mem_cons_of_mem _ member)
    rw [scanSizes, ite_eq_right (by omega)]
    exact ih restNonnegative fits

theorem accepted_offsets {chunkSize headerSize sizes result}
    (success : offsets chunkSize (some headerSize) sizes = .ok result) :
    result.Pairwise (· ≤ ·) ∧ (∀ value ∈ result, headerSize ≤ value ∧ value ≤ chunkSize) ∧
      result.length = sizes.length + 1 ∧ headerSize + (sizes.map Int.toNat).sum ≤ chunkSize := by
  unfold offsets at success
  cases scan : scanSizes chunkSize sizes 0 [0] with
  | error error => simp [scan, bind, Except.bind] at success
  | ok scanned =>
    obtain ⟨reversedOffsets, payloadSize⟩ := scanned
    simp only [scan, bind, Except.bind] at success
    split at success
    · rename_i fits
      simp only [pure, Except.pure, Except.ok.injEq] at success
      subst result
      obtain ⟨bounded, ordered, payload, length⟩ :=
        scanSizes_properties (by simp) (by simp) scan
      refine ⟨?_, ?_, ?_, ?_⟩
      · rw [List.pairwise_map, List.pairwise_reverse]
        exact ordered.imp (fun h => Nat.add_le_add_left h _)
      · intro value member
        obtain ⟨offset, offsetMember, rfl⟩ := List.mem_map.mp member
        have := bounded offset (List.mem_reverse.mp offsetMember)
        omega
      · simpa [Nat.add_comm] using length
      · simpa [payload] using fits
    · contradiction

theorem incomplete_size_header_rejected (chunkSize : Nat) (sizes : List Int) :
    ∃ error, offsets chunkSize none sizes = .error error := by
  unfold offsets
  cases scanSizes chunkSize sizes 0 [0] with
  | error error => exact ⟨error, rfl⟩
  | ok scanned =>
    cases scanned
    exact ⟨.incompleteSizeHeader, rfl⟩

theorem truncated_payload_rejected {chunkSize headerSize : Nat} {sizes : List Int}
    (truncated : chunkSize < headerSize + (sizes.map Int.toNat).sum) :
    ∃ error, offsets chunkSize (some headerSize) sizes = .error error := by
  cases computed : offsets chunkSize (some headerSize) sizes with
  | error error => exact ⟨error, rfl⟩
  | ok result =>
    have fits := (accepted_offsets computed).2.2.2
    omega

theorem truncated_payload_error {chunkSize headerSize : Nat} {sizes : List Int}
    (nonnegative : ∀ size ∈ sizes, 0 ≤ size)
    (payloadFits : (sizes.map Int.toNat).sum ≤ chunkSize)
    (truncated : chunkSize < headerSize + (sizes.map Int.toNat).sum) :
    offsets chunkSize (some headerSize) sizes = .error .truncatedPayload := by
  obtain ⟨result, scanned⟩ := scanSizes_complete (offset := 0) (reversedOffsets := [0])
    nonnegative (by simpa using payloadFits)
  simp [offsets, scanned, bind, Except.bind, Nat.not_le.mpr truncated]
  rfl

end ParserProofs.KlibIrIndex
