set_option warningAsError true

namespace ParserProofs.SyntheticSymbolScheme

def bandBase : Nat := 10000
def kindCount : Nat := 9
def bandLimit : Nat := 1000000
def firstBandCapacity : Nat := (bandLimit - bandBase) / kindCount
def overflowBandBase : Nat := 800000000
def overflowBandLimit : Nat := 900000000
def maxOriginalRawValue : Nat := firstBandCapacity + (overflowBandLimit - overflowBandBase) / kindCount - 1
def mirrorBandBase : Nat := 1000000000
def accessorReceiverBandBase : Nat := 900000000
def int32Max : Nat := 2147483647
def maxMirrorOriginalMagnitude : Nat := (int32Max - mirrorBandBase) / kindCount - 1

def kindReceiver : Nat := 0
def kindReifiedKType : Nat := 9
def kindLambdaReceiver : Nat := 10
def reifiedKTypeBandBase : Nat := 600000000
def reifiedKTypeMagnitudeLimit : Nat := 100000000
def lambdaReceiverBandBase : Nat := 300000000

def encode (kind sign magnitude : Nat) : List Nat :=
  if kind >= kindCount || sign > 1 then [0]
  else if sign == 0 then
    if magnitude > maxOriginalRawValue then [0]
    else if magnitude < firstBandCapacity then
      [1, bandBase + kindCount * magnitude + kind]
    else
      [1, overflowBandBase + kindCount * (magnitude - firstBandCapacity) + kind]
  else if kind == kindReceiver && magnitude >= overflowBandBase && magnitude < overflowBandLimit then
    [1, accessorReceiverBandBase + magnitude - overflowBandBase]
  else if magnitude <= maxMirrorOriginalMagnitude then
    [1, mirrorBandBase + kindCount * magnitude + kind]
  else [0]

-- The original nine-way encoding and its decoder/proofs remain unchanged.
-- These two additional, encode-only families use their persisted separate bands.
-- Return [valid, resultSign, resultMagnitude], not a signed value narrowed by
-- the FFI. For lambda receivers preserve the historical Int32 clamp for every
-- signed ExprID, including invalid/unreachable negative or exceptionally large
-- IDs. Keep the original accessor decoder unchanged: the clamped lambda
-- mapping is not reversible over that entire input domain.
def encodeSigned (kind sign magnitude : Nat) : List Nat :=
  if kind == kindReifiedKType then
    if sign <= 1 && magnitude < reifiedKTypeMagnitudeLimit then
      [1, 1, reifiedKTypeBandBase + 2 * magnitude + sign]
    else [0]
  else if kind == kindLambdaReceiver then
    if sign == 0 && magnitude <= int32Max then
      [1, 1, min (int32Max + 1) (lambdaReceiverBandBase + magnitude)]
    else if sign == 1 && magnitude <= int32Max + 1 then
      if magnitude >= lambdaReceiverBandBase then
        [1, 0, magnitude - lambdaReceiverBandBase]
      else
        [1, 1, lambdaReceiverBandBase - magnitude]
    else [0]
  else
    match encode kind sign magnitude with
    | [1, encoded] => [1, 1, encoded]
    | _ => [0]

def decode (sign magnitude : Nat) : List Nat :=
  if sign != 1 then [0]
  else if magnitude >= accessorReceiverBandBase && magnitude < mirrorBandBase then
    [1, kindReceiver, 1, overflowBandBase + magnitude - accessorReceiverBandBase]
  else
    let indexed :=
      if magnitude >= bandBase && magnitude < bandLimit then
        some (bandBase, 0, 0)
      else if magnitude >= overflowBandBase && magnitude < overflowBandLimit then
        some (overflowBandBase, 0, firstBandCapacity)
      else if magnitude >= mirrorBandBase && magnitude <= int32Max then
        some (mirrorBandBase, 1, 0)
      else none
    match indexed with
    | none => [0]
    | some (base, originalSign, originalOffset) =>
      let index := magnitude - base
      let kind := index % kindCount
      [1, kind, originalSign, originalOffset + index / kindCount]

def roundTrip (kind sign magnitude : Nat) : Bool :=
  match encode kind sign magnitude with
  | [1, encoded] => decode 1 encoded = [1, kind, sign, magnitude]
  | _ => false

private theorem firstBandCapacity_eq : firstBandCapacity = 110000 := rfl
private theorem maxOriginalRawValue_eq : maxOriginalRawValue = 11221110 := rfl
private theorem maxMirrorOriginalMagnitude_eq : maxMirrorOriginalMagnitude = 127498182 := rfl

private theorem decode_band (kind magnitude : Nat) (hKind : kind < kindCount) (hMag : magnitude < firstBandCapacity) :
    decode 1 (bandBase + kindCount * magnitude + kind) = [1, kind, 0, magnitude] := by
  have hKind' : kind < 9 := hKind
  have hMag' : magnitude < 110000 := by simpa [firstBandCapacity_eq] using hMag
  unfold decode
  split
  · rename_i h; simp at h
  · split
    · rename_i h
      simp only [Bool.and_eq_true, decide_eq_true_eq] at h
      simp only [bandBase, kindCount, accessorReceiverBandBase] at h
      omega
    · split
      · dsimp only
        have hMod : (bandBase + kindCount * magnitude + kind - bandBase) % kindCount = kind := by
          simp only [bandBase, kindCount]; omega
        have hDiv : (bandBase + kindCount * magnitude + kind - bandBase) / kindCount = magnitude := by
          simp only [bandBase, kindCount]; omega
        rw [hMod, hDiv, Nat.zero_add]
      · rename_i h
        exfalso; apply h
        simp only [Bool.and_eq_true, decide_eq_true_eq]
        simp only [bandBase, kindCount, bandLimit]
        omega

private theorem decode_overflow (kind magnitude : Nat)
    (hKind : kind < kindCount) (hLow : firstBandCapacity ≤ magnitude) (hHigh : magnitude ≤ maxOriginalRawValue) :
    decode 1 (overflowBandBase + kindCount * (magnitude - firstBandCapacity) + kind) = [1, kind, 0, magnitude] := by
  have hKind' : kind < 9 := hKind
  have hLow' : 110000 ≤ magnitude := by simpa [firstBandCapacity_eq] using hLow
  have hHigh' : magnitude ≤ 11221110 := by simpa [maxOriginalRawValue_eq] using hHigh
  unfold decode
  split
  · rename_i h; simp at h
  · split
    · rename_i h
      simp only [Bool.and_eq_true, decide_eq_true_eq] at h
      simp only [overflowBandBase, kindCount, firstBandCapacity_eq, accessorReceiverBandBase] at h
      omega
    · split
      · rename_i h
        simp only [Bool.and_eq_true, decide_eq_true_eq] at h
        simp only [overflowBandBase, kindCount, firstBandCapacity_eq, bandLimit] at h
        omega
      · split
        · dsimp only
          have hMod : (overflowBandBase + kindCount * (magnitude - firstBandCapacity) + kind - overflowBandBase) % kindCount = kind := by
            simp only [overflowBandBase, kindCount, firstBandCapacity_eq]; omega
          have hDiv : firstBandCapacity + (overflowBandBase + kindCount * (magnitude - firstBandCapacity) + kind - overflowBandBase) / kindCount = magnitude := by
            simp only [overflowBandBase, kindCount, firstBandCapacity_eq]; omega
          rw [hMod, hDiv]
        · rename_i h
          exfalso; apply h
          simp only [Bool.and_eq_true, decide_eq_true_eq]
          simp only [overflowBandBase, overflowBandLimit, kindCount, firstBandCapacity_eq]
          omega

private theorem decode_accessor (magnitude : Nat)
    (hLow : overflowBandBase ≤ magnitude) (hHigh : magnitude < overflowBandLimit) :
    decode 1 (accessorReceiverBandBase + magnitude - overflowBandBase) = [1, kindReceiver, 1, magnitude] := by
  have hLow' : 800000000 ≤ magnitude := hLow
  have hHigh' : magnitude < 900000000 := hHigh
  unfold decode
  split
  · rename_i h; simp at h
  · split
    · have hEq : overflowBandBase + (accessorReceiverBandBase + magnitude - overflowBandBase) - accessorReceiverBandBase = magnitude := by
        simp only [overflowBandBase, accessorReceiverBandBase]; omega
      rw [hEq]
    · rename_i h
      exfalso; apply h
      simp only [Bool.and_eq_true, decide_eq_true_eq]
      simp only [overflowBandBase, accessorReceiverBandBase, mirrorBandBase]
      omega

private theorem decode_mirror (kind magnitude : Nat)
    (hKind : kind < kindCount) (hMag : magnitude ≤ maxMirrorOriginalMagnitude) :
    decode 1 (mirrorBandBase + kindCount * magnitude + kind) = [1, kind, 1, magnitude] := by
  have hKind' : kind < 9 := hKind
  have hMag' : magnitude ≤ 127498182 := by simpa [maxMirrorOriginalMagnitude_eq] using hMag
  unfold decode
  split
  · rename_i h; simp at h
  · split
    · rename_i h
      simp only [Bool.and_eq_true, decide_eq_true_eq] at h
      simp only [mirrorBandBase, kindCount] at h
      omega
    · split
      · rename_i h
        simp only [Bool.and_eq_true, decide_eq_true_eq] at h
        simp only [mirrorBandBase, kindCount, bandLimit] at h
        omega
      · split
        · rename_i h
          simp only [Bool.and_eq_true, decide_eq_true_eq] at h
          simp only [mirrorBandBase, kindCount, overflowBandLimit] at h
          omega
        · split
          · dsimp only
            have hMod : (mirrorBandBase + kindCount * magnitude + kind - mirrorBandBase) % kindCount = kind := by
              simp only [mirrorBandBase, kindCount]; omega
            have hDiv : (mirrorBandBase + kindCount * magnitude + kind - mirrorBandBase) / kindCount = magnitude := by
              simp only [mirrorBandBase, kindCount]; omega
            rw [hMod, hDiv, Nat.zero_add]
          · rename_i h
            exfalso; apply h
            simp only [Bool.and_eq_true, decide_eq_true_eq]
            simp only [mirrorBandBase, kindCount, int32Max]
            omega

theorem decode_encode_success (kind sign magnitude encoded : Nat)
    (h : encode kind sign magnitude = [1, encoded]) :
    decode 1 encoded = [1, kind, sign, magnitude] := by
  unfold encode at h
  split at h
  · simp at h
  · rename_i hValid
    have hKS : kind < kindCount ∧ sign ≤ 1 := by
      simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hValid
      omega
    split at h
    · rename_i hSign0
      have hS : sign = 0 := by simpa using hSign0
      subst hS
      split at h
      · simp at h
      · rename_i hNotGt
        split at h
        · rename_i hFirst
          injection h with _ hTail
          injection hTail with hEnc
          subst hEnc
          exact decode_band kind magnitude hKS.1 hFirst
        · rename_i hNotFirst
          injection h with _ hTail
          injection hTail with hEnc
          subst hEnc
          exact decode_overflow kind magnitude hKS.1 (Nat.le_of_not_lt hNotFirst) (Nat.le_of_not_lt hNotGt)
    · rename_i hSignNot0
      have hS : sign = 1 := by
        simp only [beq_iff_eq] at hSignNot0
        omega
      subst hS
      split at h
      · rename_i hAcc
        have hAccB : kind = kindReceiver ∧ overflowBandBase ≤ magnitude ∧ magnitude < overflowBandLimit := by
          simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hAcc
          exact ⟨hAcc.1.1, hAcc.1.2, hAcc.2⟩
        rcases hAccB with ⟨hKR, hLow, hHigh⟩
        have hEnc : accessorReceiverBandBase + magnitude - overflowBandBase = encoded :=
          (List.cons.inj (List.cons.inj h).2).1
        have hDec := decode_accessor magnitude hLow hHigh
        rw [← hEnc, hKR]
        exact hDec
      · split at h
        · rename_i hMir
          injection h with _ hTail
          injection hTail with hEnc
          subst hEnc
          exact decode_mirror kind magnitude hKS.1 hMir
        · simp at h

theorem positive_round_trips (kind magnitude : Nat)
    (hKind : kind < kindCount) (hMag : magnitude ≤ maxOriginalRawValue) :
    roundTrip kind 0 magnitude = true := by
  have hEnc :
      encode kind 0 magnitude =
        if magnitude < firstBandCapacity then
          [1, bandBase + kindCount * magnitude + kind]
        else
          [1, overflowBandBase + kindCount * (magnitude - firstBandCapacity) + kind] := by
    unfold encode
    split
    · rename_i h
      simp only [Bool.or_eq_true, decide_eq_true_eq] at h
      omega
    · split
      · split
        · rename_i h; omega
        · rfl
      · rename_i h; simp at h
  unfold roundTrip
  rw [hEnc]
  by_cases hFirst : magnitude < firstBandCapacity
  · simp only [hFirst, ↓reduceIte, decode_band kind magnitude hKind hFirst, decide_true]
  · simp only [hFirst, ↓reduceIte,
      decode_overflow kind magnitude hKind (Nat.le_of_not_lt hFirst) hMag, decide_true]

theorem accessor_receiver_round_trips (magnitude : Nat)
    (hLow : overflowBandBase ≤ magnitude) (hHigh : magnitude < overflowBandLimit) :
    roundTrip kindReceiver 1 magnitude = true := by
  have hEnc :
      encode kindReceiver 1 magnitude =
        [1, accessorReceiverBandBase + magnitude - overflowBandBase] := by
    unfold encode
    split
    · rename_i h
      simp only [Bool.or_eq_true, decide_eq_true_eq] at h
      have : kindReceiver = 0 := rfl
      have : kindCount = 9 := rfl
      omega
    · split
      · rename_i h; simp at h
      · split
        · rfl
        · rename_i h
          exfalso; apply h
          simp only [Bool.and_eq_true, beq_self_eq_true, decide_eq_true_eq]
          exact ⟨⟨trivial, hLow⟩, hHigh⟩
  unfold roundTrip
  rw [hEnc]
  simp only [decode_accessor magnitude hLow hHigh, decide_true]

theorem mirror_round_trips (kind magnitude : Nat)
    (hKind : kind < kindCount) (hMag : magnitude ≤ maxMirrorOriginalMagnitude) :
    roundTrip kind 1 magnitude = true := by
  have hMag' : magnitude ≤ 127498182 := by simpa [maxMirrorOriginalMagnitude_eq] using hMag
  have hEnc :
      encode kind 1 magnitude = [1, mirrorBandBase + kindCount * magnitude + kind] := by
    unfold encode
    split
    · rename_i h
      simp only [Bool.or_eq_true, decide_eq_true_eq] at h
      omega
    · split
      · rename_i h; simp at h
      · split
        · rename_i h
          simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
          have : overflowBandBase = 800000000 := rfl
          omega
        · rfl
  unfold roundTrip
  rw [hEnc]
  simp only [decode_mirror kind magnitude hKind hMag, decide_true]

theorem distinct_canonical_inputs_do_not_collide
    (k1 s1 m1 k2 s2 m2 encoded : Nat)
    (h1 : encode k1 s1 m1 = [1, encoded])
    (h2 : encode k2 s2 m2 = [1, encoded]) :
    k1 = k2 ∧ s1 = s2 ∧ m1 = m2 := by
  have d1 := decode_encode_success k1 s1 m1 encoded h1
  have d2 := decode_encode_success k2 s2 m2 encoded h2
  rw [d1] at d2
  injection d2 with _ hTail1
  injection hTail1 with hK hTail2
  injection hTail2 with hS hTail3
  injection hTail3 with hM
  exact ⟨hK, hS, hM⟩

theorem outputs_fit_int32 (kind sign magnitude encoded : Nat)
    (h : encode kind sign magnitude = [1, encoded]) :
    encoded ≤ int32Max := by
  unfold encode at h
  split at h
  · simp at h
  · rename_i hValid
    have hK : kind < 9 := by
      simp only [Bool.or_eq_true, decide_eq_true_eq, not_or] at hValid
      simp only [kindCount] at hValid
      omega
    split at h
    · split at h
      · simp at h
      · rename_i hNotGt
        have hMagMax : magnitude ≤ 11221110 := by
          have := Nat.le_of_not_lt hNotGt
          simpa [maxOriginalRawValue_eq] using this
        split at h
        · rename_i hFirst
          have hFirst' : magnitude < 110000 := by simpa [firstBandCapacity_eq] using hFirst
          injection h with _ hTail
          injection hTail with hEnc
          simp only [bandBase, kindCount, int32Max] at hEnc ⊢
          omega
        · injection h with _ hTail
          injection hTail with hEnc
          simp only [overflowBandBase, kindCount, firstBandCapacity_eq, int32Max] at hEnc ⊢
          omega
    · split at h
      · rename_i hAcc
        simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at hAcc
        simp only [overflowBandBase, overflowBandLimit] at hAcc
        injection h with _ hTail
        injection hTail with hEnc
        simp only [accessorReceiverBandBase, overflowBandBase, int32Max] at hEnc ⊢
        omega
      · split at h
        · rename_i hMir
          have hMir' : magnitude ≤ 127498182 := by simpa [maxMirrorOriginalMagnitude_eq] using hMir
          injection h with _ hTail
          injection hTail with hEnc
          simp only [mirrorBandBase, kindCount, int32Max] at hEnc ⊢
          omega
        · simp at h

theorem decode_rejects_non_one_sign (sign magnitude : Nat) (hSign : sign ≠ 1) :
    decode sign magnitude = [0] := by
  unfold decode
  simp [hSign]

end ParserProofs.SyntheticSymbolScheme
