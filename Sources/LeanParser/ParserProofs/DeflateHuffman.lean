import Init

namespace ParserProofs.DeflateHuffman

structure Table where
  counts : Array Nat
  symbols : Array Nat
  maxLength : Nat
  prefixLength : Nat
  prefixes : Array Nat

def invalidLength (length : Int) : Bool :=
  decide (length < 0 ∨ 15 < length)

def nextEnd (previous count : Nat) : Nat :=
  2 * previous + count

def endAt (counts : List Nat) (previous : Nat) : Nat :=
  counts.foldl nextEnd previous

def prefixFits : List Nat → Nat → Nat → Bool
  | [], _, _ => true
  | count :: rest, previous, capacity =>
    let endpoint := nextEnd previous count
    endpoint ≤ capacity && prefixFits rest endpoint (2 * capacity)

def reverseBits (width code : Nat) : Nat := Id.run do
  let mut code := code
  let mut reversed := 0
  for _ in [:width] do
    reversed := (reversed <<< 1) ||| (code &&& 1)
    code := code >>> 1
  return reversed

def fillPrefixes (counts : List Nat) (symbols : Array Nat) (length : Nat) : Array Nat := Id.run do
  let capacity := 1 <<< length
  let mut prefixes := Array.replicate capacity 0
  let mut previous := 0
  let mut offset := 0
  let mut width := 1
  for count in counts do
    let first := 2 * previous
    let stride := 1 <<< width
    for index in [:count] do
      let slot := reverseBits width (first + index)
      let entry := (symbols[offset + index]! <<< 4) ||| width
      for suffix in [:(capacity >>> width)] do
        prefixes := prefixes.set! (slot + suffix * stride) entry
    offset := offset + count
    previous := nextEnd previous count
    width := width + 1
  return prefixes

def makePrefixes (counts : Array Nat) (symbols : Array Nat) (length : Nat) : Array Nat :=
  let shortCounts := (counts.toList.drop 1).take length
  if length > 0 && prefixFits shortCounts 0 2 then
    fillPrefixes shortCounts symbols length
  else #[]

def buildValid (lengths : List Int) : Table := Id.run do
  let mut buckets : Array (Array Nat) := Array.replicate 16 #[]
  let mut maxLength := 0
  for (length, symbol) in lengths.zipIdx do
    let width := length.toNat
    buckets := buckets.modify width (·.push symbol)
    maxLength := max maxLength width
  let counts := buckets.map Array.size
  let symbols := (buckets.extract 1 16).foldl (· ++ ·) #[]
  let symbols := symbols ++ Array.replicate (lengths.length - symbols.size) 0
  let prefixLength := min maxLength 8
  return ⟨counts, symbols, maxLength, prefixLength, makePrefixes counts symbols prefixLength⟩

def build (lengths : List Int) : Except Int Table :=
  match lengths.find? invalidLength with
  | some length => .error length
  | none => .ok (buildValid lengths)

theorem invalidLength_iff (length : Int) :
    invalidLength length = true ↔ length < 0 ∨ 15 < length := by
  simp [invalidLength]

theorem build_rejects_first_invalid {lengths : List Int} {length : Int} :
    build lengths = .error length ↔ lengths.find? invalidLength = some length := by
  cases found : lengths.find? invalidLength <;> simp [build, found]

private theorem scale_succ (base n : Nat) :
    base * 2 ^ (n + 1) = (2 * base) * 2 ^ n := by
  rw [Nat.pow_succ]
  ac_rfl

theorem endAt_lower (counts : List Nat) (previous : Nat) :
    previous * 2 ^ counts.length ≤ endAt counts previous := by
  induction counts generalizing previous with
  | nil => simp [endAt]
  | cons count rest ih =>
    rw [List.length_cons, scale_succ]
    exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.le_add_right _ _)) (ih _)

theorem prefixFits_iff (counts : List Nat) (previous capacity : Nat) :
    prefixFits counts previous capacity = true ↔
      counts = [] ∨ endAt counts previous ≤ capacity * 2 ^ (counts.length - 1) := by
  induction counts generalizing previous capacity with
  | nil => simp [prefixFits]
  | cons count rest ih =>
    cases rest with
    | nil => simp [prefixFits, endAt]
    | cons next tail =>
      change (decide (nextEnd previous count ≤ capacity) &&
        prefixFits (next :: tail) (nextEnd previous count) (2 * capacity)) = true ↔ _
      simp only [Bool.and_eq_true, decide_eq_true_eq, ih, List.cons_ne_nil, false_or,
        List.length_cons, Nat.add_sub_cancel, scale_succ]
      constructor
      · exact And.right
      · intro upper
        refine ⟨?_, upper⟩
        have lower := endAt_lower (next :: tail) (nextEnd previous count)
        rw [List.length_cons, scale_succ] at lower
        have ordered := Nat.le_trans lower upper
        exact Nat.le_of_mul_le_mul_left
          (Nat.le_of_mul_le_mul_right ordered (Nat.two_pow_pos _)) (by decide)

inductive Matches : List Nat → Nat → Nat → Nat → Nat → Prop where
  | here {count rest previous word index} (inCount : index < count)
      (lo : (2 * previous + index) * 2 ^ rest.length ≤ word)
      (hi : word < (2 * previous + index + 1) * 2 ^ rest.length) :
      Matches (count :: rest) previous word 0 index
  | later {count rest previous word width index}
      (matchLater : Matches rest (nextEnd previous count) word width index) :
      Matches (count :: rest) previous word (width + 1) index

theorem Matches.bounds {counts previous word width index}
    (h : Matches counts previous word width index) :
    previous * 2 ^ counts.length ≤ word ∧ word < endAt counts previous := by
  induction h with
  | @here count rest previous word index inCount lo hi =>
    refine ⟨?_, ?_⟩
    · rw [List.length_cons, scale_succ]
      exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.le_add_right _ _)) lo
    · have step : 2 * previous + index + 1 ≤ nextEnd previous count := by
        unfold nextEnd
        omega
      exact Nat.lt_of_lt_of_le hi
        (Nat.le_trans (Nat.mul_le_mul_right _ step) (endAt_lower rest _))
  | @later count rest previous word width index _ ih =>
    refine ⟨?_, ih.2⟩
    rw [List.length_cons, scale_succ]
    exact Nat.le_trans (Nat.mul_le_mul_right _ (Nat.le_add_right _ _)) ih.1

theorem Matches.unique {counts previous word width index otherWidth otherIndex}
    (h : Matches counts previous word width index)
    (other : Matches counts previous word otherWidth otherIndex) :
    width = otherWidth ∧ index = otherIndex := by
  induction h generalizing otherWidth otherIndex with
  | @here count rest previous word index inCount lo hi =>
    cases other with
    | here _ otherLo otherHi =>
      have shift : 0 < 2 ^ rest.length := Nat.two_pow_pos _
      have sameCode (code : Nat) (lower : code * 2 ^ rest.length ≤ word)
          (upper : word < (code + 1) * 2 ^ rest.length) :
          word / 2 ^ rest.length = code := by
        have := (Nat.le_div_iff_mul_le shift).2 lower
        have := (Nat.div_lt_iff_lt_mul shift).2 upper
        omega
      have := (sameCode _ lo hi).symm.trans (sameCode _ otherLo otherHi)
      exact ⟨rfl, by omega⟩
    | later matchLater =>
      have step : 2 * previous + index + 1 ≤ nextEnd previous count := by
        unfold nextEnd
        omega
      exact False.elim ((Nat.not_le_of_lt hi)
        (Nat.le_trans (Nat.mul_le_mul_right _ step) matchLater.bounds.1))
  | @later count rest previous word width index matchLater ih =>
    cases other with
    | here inCount otherLo hi =>
      rename_i otherIndex
      have step : 2 * previous + otherIndex + 1 ≤ nextEnd previous count := by
        unfold nextEnd
        omega
      exact False.elim ((Nat.not_le_of_lt hi)
        (Nat.le_trans (Nat.mul_le_mul_right _ step) matchLater.bounds.1))
    | later otherLater =>
      obtain ⟨sameWidth, sameIndex⟩ := ih otherLater
      simp [sameWidth, sameIndex]

theorem exists_matches_iff (counts : List Nat) (previous word : Nat) :
    (∃ width index, Matches counts previous word width index) ↔
      previous * 2 ^ counts.length ≤ word ∧ word < endAt counts previous := by
  constructor
  · rintro ⟨_, _, m⟩
    exact m.bounds
  · intro ⟨lo, hi⟩
    induction counts generalizing previous with
    | nil => simp [endAt] at lo hi; omega
    | cons count rest ih =>
      by_cases inLater : nextEnd previous count * 2 ^ rest.length ≤ word
      · obtain ⟨width, index, matchLater⟩ := ih _ inLater hi
        exact ⟨width + 1, index, .later matchLater⟩
      · have shift : 0 < 2 ^ rest.length := Nat.two_pow_pos _
        have first : 2 * previous ≤ word / 2 ^ rest.length := by
          apply (Nat.le_div_iff_mul_le shift).2
          simpa [scale_succ] using lo
        have last : word / 2 ^ rest.length < nextEnd previous count :=
          (Nat.div_lt_iff_lt_mul shift).2 (Nat.lt_of_not_ge inLater)
        let index := word / 2 ^ rest.length - 2 * previous
        have code : 2 * previous + index = word / 2 ^ rest.length := by dsimp [index]; omega
        have inCount : index < count := by unfold nextEnd at last; omega
        refine ⟨0, index, .here inCount ?_ ?_⟩
        · rw [code]
          exact Nat.div_mul_le_self _ _
        · rw [code]
          exact (Nat.div_lt_iff_lt_mul shift).1 (Nat.lt_succ_self _)

theorem legacyIndex_iff (previous count word tailBits index : Nat) :
    (let code := word / 2 ^ tailBits
     2 * previous ≤ code ∧ code - 2 * previous < count ∧ index = code - 2 * previous) ↔
      index < count ∧ (2 * previous + index) * 2 ^ tailBits ≤ word ∧
        word < (2 * previous + index + 1) * 2 ^ tailBits := by
  have power : 0 < 2 ^ tailBits := Nat.two_pow_pos _
  rw [← Nat.le_div_iff_mul_le power, ← Nat.div_lt_iff_lt_mul power]
  omega

theorem prefixFits_fromRoot (counts : List Nat) :
    prefixFits counts 0 2 = true ↔ endAt counts 0 ≤ 2 ^ counts.length := by
  cases counts with
  | nil => simp [prefixFits, endAt]
  | cons count rest =>
    rw [prefixFits_iff]
    simp only [List.cons_ne_nil, false_or, List.length_cons, Nat.add_sub_cancel]
    rw [Nat.pow_succ, Nat.mul_comm]

theorem makePrefixes_disabled {counts symbols length}
    (overflow : 2 ^ ((counts.toList.drop 1).take length).length <
      endAt ((counts.toList.drop 1).take length) 0) :
    makePrefixes counts symbols length = #[] := by
  let shortCounts := (counts.toList.drop 1).take length
  have disabled : prefixFits shortCounts 0 2 = false := by
    cases fits : prefixFits shortCounts 0 2
    · rfl
    · exact False.elim (Nat.not_lt_of_ge ((prefixFits_fromRoot _).1 fits) overflow)
  change (if decide (length > 0) && prefixFits shortCounts 0 2 then
    fillPrefixes shortCounts symbols length else #[]) = #[]
  simp [disabled]

theorem noMatchingCode_iff (counts : List Nat) (word : Nat) :
    (¬ ∃ width index, Matches counts 0 word width index) ↔ endAt counts 0 ≤ word := by
  rw [exists_matches_iff]
  simp

end ParserProofs.DeflateHuffman
