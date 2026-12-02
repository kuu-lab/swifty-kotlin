import Init.Data.String.Basic
import Init.Omega

namespace TemplateIdentifier

/-- ASCII scalars are passed directly. For other scalars, the host supplies
    Unicode ID_Start and ID_Continue in bits 21 and 22. -/
def accepts (scalar : UInt32) (isStart : Bool) : Bool :=
  if scalar < 0x80 then
    let lower := scalar ||| 0x20
    (0x61 ≤ lower && lower ≤ 0x7A) || scalar == 0x5F ||
      (!isStart && 0x30 ≤ scalar && scalar ≤ 0x39)
  else
    scalar &&& (if isStart then 0x200000 else 0x400000) != 0

theorem unicodeStartUsesIDStart (scalar : UInt32) (h : ¬ scalar < 0x80) :
    accepts scalar true = (scalar &&& 0x200000 != 0) := by
  simp [accepts, h]

theorem unicodeContinuationUsesIDContinue (scalar : UInt32) (h : ¬ scalar < 0x80) :
    accepts scalar false = (scalar &&& 0x400000 != 0) := by
  simp [accepts, h]

theorem dollarStopsName : accepts 0x24 true = false ∧ accepts 0x24 false = false := by
  decide

def utf8Width (scalar : UInt32) : Nat :=
  let value := scalar &&& 0x1FFFFF
  if value ≤ 0x7F then 1
  else if value ≤ 0x7FF then 2
  else if value ≤ 0xFFFF then 3
  else 4

theorem utf8WidthOfScalar (scalar : UInt32) (c : Char)
    (value : scalar &&& 0x1FFFFF = c.val) : utf8Width scalar = c.utf8Size := by
  simp [utf8Width, value, Char.utf8Size]

def acceptedWidth (scalar : UInt32) (isStart : Bool) : Nat :=
  if accepts scalar isStart then utf8Width scalar else 0

/-- Read only scalar boundaries. The byte limit bounds the reads even for
    a reader whose classification or scalar value does not fit the source. -/
@[specialize] def scan (read : Nat → UInt32) (limit : Nat) (start : Nat) (isStart : Bool) : Nat :=
  if start < limit then
    let width := acceptedWidth (read start) isStart
    if 0 < width ∧ width ≤ limit - start then
      scan read limit (start + width) false
    else start
  else start
termination_by limit - start

/-- Each step consumes one accepted scalar at its UTF-8 width. After the
    first scalar, the scan applies the continuation rule. -/
inductive Prefix (read : Nat → UInt32) : Nat → Bool → Nat → Prop where
  | empty : Prefix read start isStart start
  | next (accepted : accepts (read start) isStart = true)
      (rest : Prefix read (start + utf8Width (read start)) false stop) :
      Prefix read start isStart stop

theorem Prefix.ordered {read : Nat → UInt32} (path : Prefix read start isStart stop) : start ≤ stop := by
  induction path with
  | empty => exact Nat.le_refl _
  | next _ _ ih => omega

theorem scanStopsAtFirstRejection (read : Nat → UInt32) (limit start : Nat) (isStart : Bool)
    (inBounds : start ≤ limit) :
    let stop := scan read limit start isStart
    Prefix read start isStart stop ∧ stop ≤ limit ∧
      (stop = limit ∨ acceptedWidth (read stop) (isStart && stop == start) = 0 ∨
        limit - stop < acceptedWidth (read stop) (isStart && stop == start)) := by
  rw [scan]
  split
  next beforeEnd =>
    dsimp only
    let width := acceptedWidth (read start) isStart
    split
    next fits =>
      change 0 < width ∧ width ≤ limit - start at fits
      have later := scanStopsAtFirstRejection read limit (start + width) false (by omega)
      have accepted : accepts (read start) isStart = true := by
        cases h : accepts (read start) isStart
        · simp [width, acceptedWidth, h] at fits
        · rfl
      have pastStart : scan read limit (start + width) false ≠ start := by
        have := later.1.ordered
        omega
      change Prefix read start isStart (scan read limit (start + width) false) ∧ _
      refine ⟨.next accepted ?_, later.2.1, ?_⟩
      · simpa [width, acceptedWidth, accepted] using later.1
      · have sameStart : (scan read limit (start + width) false == start) = false :=
          beq_eq_false_iff_ne.mpr pastStart
        change _ ∨ acceptedWidth _ (isStart && (scan read limit (start + width) false == start)) = 0 ∨
          _ < acceptedWidth _ (isStart && (scan read limit (start + width) false == start))
        rw [sameStart, Bool.and_false]
        simpa using later.2.2
    next rejected =>
      refine ⟨.empty, inBounds, Or.inr ?_⟩
      simp only [beq_self_eq_true, Bool.and_true]
      omega
  next atEnd =>
    exact ⟨.empty, inBounds, Or.inl (by omega)⟩
termination_by limit - start

end TemplateIdentifier
