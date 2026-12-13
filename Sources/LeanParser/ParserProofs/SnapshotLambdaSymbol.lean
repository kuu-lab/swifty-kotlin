namespace ParserProofs.SnapshotLambdaSymbol

def base : Int := -1000000
def stride : Int := 256
def minSymbol : Int := -2147483648

def rawSymbol (owner slot : Int) : Int :=
  base - owner * stride - slot

def encodeLive (owner slot : Int) : Int :=
  max minSymbol (min 2147483647 (rawSymbol owner slot))

def encode (owner slot : Int) : Option Int :=
  let symbol := rawSymbol owner slot
  if 0 ≤ owner ∧ 0 ≤ slot ∧ slot < stride ∧ minSymbol ≤ symbol then
    some symbol
  else
    none

def decode (symbol : Int) : Option (Int × Int) :=
  if minSymbol ≤ symbol ∧ symbol ≤ base then
    let distance := base - symbol
    some (distance / stride, distance % stride)
  else
    none

theorem encode_range {owner slot symbol : Int} (h : encode owner slot = some symbol) :
    minSymbol ≤ symbol ∧ symbol ≤ base := by
  simp only [encode] at h
  split at h
  · simp only [Option.some.injEq] at h
    simp [rawSymbol, base, stride, minSymbol] at *
    omega
  · contradiction

theorem decode_encode {owner slot symbol : Int} (h : encode owner slot = some symbol) :
    decode symbol = some (owner, slot) := by
  have bounds := encode_range h
  simp only [decode, ite_eq_left bounds]
  simp only [encode] at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at *
    simp [rawSymbol, base, stride, minSymbol] at *
    omega
  · contradiction

theorem encode_decode {symbol owner slot : Int} (h : decode symbol = some (owner, slot)) :
    encode owner slot = some symbol := by
  unfold decode at h
  split at h
  · rename_i bounds
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    have valid : 0 ≤ owner ∧ 0 ≤ slot ∧ slot < stride ∧
        minSymbol ≤ rawSymbol owner slot := by
      simp [rawSymbol, base, stride, minSymbol] at *
      omega
    simp only [encode, ite_eq_left valid, Option.some.injEq]
    simp [rawSymbol, base, stride, minSymbol] at *
    omega
  · contradiction

theorem encode_injective {owner slot otherOwner otherSlot symbol : Int}
    (left : encode owner slot = some symbol) (right : encode otherOwner otherSlot = some symbol) :
    (owner, slot) = (otherOwner, otherSlot) :=
  Option.some.inj ((decode_encode left).symm.trans (decode_encode right))

theorem decode_rejects_regular_symbols {symbol : Int} (h : 0 ≤ symbol) :
    decode symbol = none := by
  have outside : ¬ (minSymbol ≤ symbol ∧ symbol ≤ base) := by
    simp [base, minSymbol]
    omega
  simp [decode, outside]

end ParserProofs.SnapshotLambdaSymbol
