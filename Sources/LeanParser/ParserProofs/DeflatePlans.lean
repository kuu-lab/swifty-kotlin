import Init.Omega
import Std.Tactic.BVDecide

section

/- Original module: Deflate. -/

set_option warningAsError true

namespace ParserProofs.DeflateBackReference

structure Code where
  base : Nat
  extraBitCount : Nat
  deriving DecidableEq

def lengthCode (symbol : Nat) : Option Code :=
  if symbol < 257 then none
  else if symbol < 265 then some ⟨symbol - 254, 0⟩
  else if symbol < 285 then
    let index := symbol - 257
    let extra := index / 4 - 1
    some ⟨(4 + index % 4) * 2 ^ extra + 3, extra⟩
  else if symbol = 285 then some ⟨258, 0⟩
  else none

def distanceCode (symbol : Nat) : Option Code :=
  if symbol < 4 then some ⟨symbol + 1, 0⟩
  else if symbol < 30 then
    let extra := symbol / 2 - 1
    some ⟨(2 + symbol % 2) * 2 ^ extra + 1, extra⟩
  else none

theorem lengthCode_valid (symbol : Nat) :
    (lengthCode symbol).isSome = true ↔ 257 ≤ symbol ∧ symbol ≤ 285 := by
  unfold lengthCode
  split
  · simp; omega
  · split
    · simp; omega
    · split
      · simp; omega
      · split <;> simp_all <;> omega

theorem distanceCode_valid (symbol : Nat) :
    (distanceCode symbol).isSome = true ↔ symbol < 30 := by
  unfold distanceCode
  split
  · simp; omega
  · split <;> simp_all

theorem lengthCode_table :
    (List.range 29).map (fun index => lengthCode (257 + index)) =
      ([⟨3, 0⟩, ⟨4, 0⟩, ⟨5, 0⟩, ⟨6, 0⟩, ⟨7, 0⟩, ⟨8, 0⟩, ⟨9, 0⟩, ⟨10, 0⟩,
        ⟨11, 1⟩, ⟨13, 1⟩, ⟨15, 1⟩, ⟨17, 1⟩, ⟨19, 2⟩, ⟨23, 2⟩, ⟨27, 2⟩, ⟨31, 2⟩,
        ⟨35, 3⟩, ⟨43, 3⟩, ⟨51, 3⟩, ⟨59, 3⟩, ⟨67, 4⟩, ⟨83, 4⟩, ⟨99, 4⟩, ⟨115, 4⟩,
        ⟨131, 5⟩, ⟨163, 5⟩, ⟨195, 5⟩, ⟨227, 5⟩, ⟨258, 0⟩] : List Code).map some := by
  decide

theorem distanceCode_table :
    (List.range 30).map distanceCode =
      ([⟨1, 0⟩, ⟨2, 0⟩, ⟨3, 0⟩, ⟨4, 0⟩, ⟨5, 1⟩, ⟨7, 1⟩, ⟨9, 2⟩, ⟨13, 2⟩,
        ⟨17, 3⟩, ⟨25, 3⟩, ⟨33, 4⟩, ⟨49, 4⟩, ⟨65, 5⟩, ⟨97, 5⟩, ⟨129, 6⟩, ⟨193, 6⟩,
        ⟨257, 7⟩, ⟨385, 7⟩, ⟨513, 8⟩, ⟨769, 8⟩, ⟨1025, 9⟩, ⟨1537, 9⟩, ⟨2049, 10⟩, ⟨3073, 10⟩,
        ⟨4097, 11⟩, ⟨6145, 11⟩, ⟨8193, 12⟩, ⟨12289, 12⟩, ⟨16385, 13⟩, ⟨24577, 13⟩] : List Code).map some := by
  decide

end ParserProofs.DeflateBackReference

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

namespace ParserProofs.DeflateHuffmanDecode

inductive Result where
  | symbol (index width : Nat)
  | empty
  | noMatch (width : Nat)
  | truncated (width : Nat)
  deriving DecidableEq

private def inputBit (word width : Nat) : Nat :=
  if word.testBit width then 1 else 0

private def scanFrom (counts : Array Nat) (word available : Nat) :
    Nat → Nat → Nat → Nat → Nat → Result
  | 0, width, _, _, _ => .noMatch width
  | remaining + 1, width, first, offset, previousCode =>
    if width < available then
      let code := 2 * previousCode + inputBit word width
      let count := counts[width + 1]!
      if first ≤ code ∧ code < first + count then
        .symbol (offset + (code - first)) (width + 1)
      else
        scanFrom counts word available remaining (width + 1) (2 * (first + count))
          (offset + count) code
    else
      .truncated width

def scan (counts : Array Nat) (word available : Nat) (maxLength : Nat) : Result :=
  match maxLength with
  | 0 => .empty
  | remaining + 1 => scanFrom counts word available (remaining + 1) 0 0 0 0

private def earlierCounts (counts : Array Nat) (width : Nat) : List Nat :=
  (List.range width).map fun i => counts[i + 1]!

private theorem earlierCounts_succ (counts : Array Nat) (width : Nat) :
    earlierCounts counts (width + 1) = earlierCounts counts width ++ [counts[width + 1]!] := by
  simp [earlierCounts, List.range_succ]

def firstCode (counts : Array Nat) (width : Nat) : Nat :=
  2 * DeflateHuffman.endAt (earlierCounts counts width) 0

def symbolOffset (counts : Array Nat) (width : Nat) : Nat :=
  (earlierCounts counts width).foldl (· + ·) 0

def prefixCode (word : Nat) : Nat → Nat
  | 0 => 0
  | width + 1 => 2 * prefixCode word width + inputBit word width

def inRange (counts : Array Nat) (word width : Nat) : Prop :=
  firstCode counts width ≤ prefixCode word (width + 1) ∧
    prefixCode word (width + 1) < firstCode counts width + counts[width + 1]!

inductive CanonicalScan (counts : Array Nat) (word available : Nat) : Nat → Nat → Result → Prop
  | noMatch : CanonicalScan counts word available 0 width (.noMatch width)
  | truncated (atEnd : available ≤ width) :
      CanonicalScan counts word available (remaining + 1) width (.truncated width)
  | symbol (hasBit : width < available) (inInterval : inRange counts word width) :
      CanonicalScan counts word available (remaining + 1) width
        (.symbol (symbolOffset counts width + (prefixCode word (width + 1) - firstCode counts width))
          (width + 1))
  | next (hasBit : width < available) (miss : ¬ inRange counts word width)
      (tail : CanonicalScan counts word available remaining (width + 1) result) :
      CanonicalScan counts word available (remaining + 1) width result

private theorem scanFrom_canonical (counts : Array Nat) (word available remaining width : Nat) :
    CanonicalScan counts word available remaining width
      (scanFrom counts word available remaining width (firstCode counts width)
        (symbolOffset counts width) (prefixCode word width)) := by
  induction remaining generalizing width with
  | zero => exact .noMatch
  | succ remaining ih =>
    rw [scanFrom]
    by_cases hasBit : width < available
    · rw [ite_eq_left hasBit]
      by_cases inInterval : inRange counts word width
      · rw [ite_eq_left (by simpa only [inRange, prefixCode] using inInterval)]
        exact .symbol hasBit inInterval
      · rw [ite_eq_right (by simpa only [inRange, prefixCode] using inInterval)]
        apply CanonicalScan.next hasBit inInterval
        have firstNext : firstCode counts (width + 1) =
            2 * (firstCode counts width + counts[width + 1]!) := by
          simp [firstCode, earlierCounts_succ, DeflateHuffman.endAt, DeflateHuffman.nextEnd,
            List.foldl_append]
        have offsetNext : symbolOffset counts (width + 1) =
            symbolOffset counts width + counts[width + 1]! := by
          simp [symbolOffset, earlierCounts_succ, List.foldl_append]
        rw [← firstNext, ← offsetNext]
        exact ih (width + 1)
    · rw [ite_eq_right hasBit]
      exact .truncated (Nat.le_of_not_gt hasBit)

theorem scan_canonical (counts : Array Nat) (word available remaining : Nat) :
    CanonicalScan counts word available (remaining + 1) 0
      (scan counts word available (remaining + 1)) := by
  exact scanFrom_canonical counts word available (remaining + 1) 0

theorem canonical_noMatch_width {counts word available remaining start width}
    (h : CanonicalScan counts word available remaining start (.noMatch width))
    (startAvailable : start ≤ available) : width = start + remaining ∧ width ≤ available := by
  generalize eq : Result.noMatch width = result at h
  induction h with
  | noMatch => cases eq; simp_all
  | truncated => cases eq
  | symbol => cases eq
  | next hasBit _ _ ih =>
    obtain ⟨endWidth, enough⟩ := ih (by omega) eq
    exact ⟨by omega, enough⟩

theorem canonical_truncated_width {counts word available remaining start width}
    (h : CanonicalScan counts word available remaining start (.truncated width))
    (startAvailable : start ≤ available) : width = available ∧ width < start + remaining := by
  generalize eq : Result.truncated width = result at h
  induction h with
  | noMatch => cases eq
  | truncated atEnd => cases eq; omega
  | symbol => cases eq
  | next hasBit _ _ ih =>
    obtain ⟨endWidth, short⟩ := ih (by omega) eq
    exact ⟨endWidth, by omega⟩

theorem canonical_symbol_location {counts word available remaining start index width}
    (h : CanonicalScan counts word available remaining start (.symbol index width)) :
    ∃ current, start ≤ current ∧ current < start + remaining ∧ current < available ∧
      width = current + 1 ∧ inRange counts word current ∧
      index = symbolOffset counts current + (prefixCode word width - firstCode counts current) ∧
      (∀ earlier, start ≤ earlier → earlier < current → ¬ inRange counts word earlier) := by
  generalize eq : Result.symbol index width = result at h
  induction h with
  | noMatch => cases eq
  | truncated => cases eq
  | @symbol current remaining hasBit inInterval =>
    cases eq
    exact ⟨current, by omega, by omega, hasBit, rfl, inInterval, rfl, by omega⟩
  | @next thisWidth remaining result _ miss _ ih =>
    obtain ⟨current, lo, hi, hasBit, consumed, inInterval, slot, prior⟩ := ih eq
    refine ⟨current, by omega, by omega, hasBit, consumed, inInterval, slot, ?_⟩
    intro earlier lower upper
    by_cases equal : earlier = thisWidth
    · simpa [equal] using miss
    · exact prior earlier (by omega) upper

theorem canonical_symbol_index_bound {counts word width}
    (h : inRange counts word width) :
    symbolOffset counts width + (prefixCode word (width + 1) - firstCode counts width) <
      symbolOffset counts (width + 1) := by
  unfold inRange at h
  simp only [symbolOffset, earlierCounts_succ, List.foldl_append, List.foldl_cons, List.foldl_nil]
  omega

@[simp] theorem scan_empty (counts : Array Nat) (word available : Nat) :
    scan counts word available 0 = .empty := rfl

end ParserProofs.DeflateHuffmanDecode

end

section

/- Original module: DeflateBitReader. -/

namespace ParserProofs.DeflateBitReader

structure State where
  buffer : UInt64
  bitCount : Nat
  index : Nat

def seek (offset : Nat) : State := ⟨0, 0, offset⟩

def lowBits (buffer count : UInt64) : UInt64 :=
  buffer &&& ((1 <<< count) - 1)

def appendByte (state : State) (byte : UInt8) : State :=
  ⟨state.buffer ||| (byte.toUInt64 <<< state.bitCount.toUInt64), state.bitCount + 8, state.index + 1⟩

def refill (byteAt : Nat → UInt8) (endIndex count : Nat) (state : State) : Nat → State
  | 0 => state
  | fuel + 1 =>
    if state.bitCount < count ∧ state.index < endIndex then
      refill byteAt endIndex count (appendByte state (byteAt state.index)) fuel
    else
      state

def consume (state : State) (count : Nat) : State :=
  ⟨state.buffer >>> count.toUInt64, state.bitCount - count, state.index⟩

def peek (state : State) (count : Nat) : Option UInt64 :=
  if count ≤ state.bitCount then some (lowBits state.buffer count.toUInt64) else none

theorem lowBits_eq_mod (buffer : UInt64) {count : Nat} (width : count ≤ 32) :
    (lowBits buffer count.toUInt64).toNat = buffer.toNat % 2 ^ count := by
  have h64 : count < 64 := by omega
  have hp : 2 ^ count < UInt64.size := Nat.pow_lt_pow_of_lt (by decide) h64
  have hc : count < UInt64.size := by change count < 2 ^ 64; omega
  have shift : ((1 : UInt64) <<< count.toUInt64).toNat = 2 ^ count := by
    rw [UInt64.toNat_shiftLeft]
    change (1 <<< (count % UInt64.size % 64)) % UInt64.size = 2 ^ count
    simp [Nat.mod_eq_of_lt hc, Nat.mod_eq_of_lt h64, Nat.shiftLeft_eq, Nat.mod_eq_of_lt hp]
  have positive : (1 : UInt64) ≤ 1 <<< count.toUInt64 := by
    rw [UInt64.le_iff_toNat_le, shift]
    exact Nat.pow_pos (by decide)
  simp [lowBits, UInt64.toNat_sub_of_le _ _ positive, shift]

theorem appendByte_preserves_low_and_places_byte (state : State) (byte : UInt8)
    (width : state.bitCount < 32)
    (fits : state.buffer >>> state.bitCount.toUInt64 = 0) :
    lowBits (appendByte state byte).buffer state.bitCount.toUInt64 = state.buffer ∧
      (appendByte state byte).buffer >>> state.bitCount.toUInt64 = byte.toUInt64 := by
  have sizeBound : state.bitCount < UInt64.size := by change state.bitCount < 2 ^ 64; omega
  have bounded : state.bitCount.toUInt64 < 32 := by
    change state.bitCount % UInt64.size < 32
    rwa [Nat.mod_eq_of_lt sizeBound]
  have byteBound : byte.toUInt64 < 256 := by
    rw [UInt64.lt_iff_toNat_lt, UInt8.toNat_toUInt64]
    exact byte.toFin.isLt
  simp only [appendByte, lowBits]
  generalize state.buffer = buffer at *
  generalize state.bitCount.toUInt64 = count at *
  generalize byte.toUInt64 = value at *
  bv_decide

theorem refill_preserves_position (byteAt : Nat → UInt8) (endIndex count fuel : Nat)
    (state : State) (inBounds : state.index ≤ endIndex) :
    let next := refill byteAt endIndex count state fuel
    next.index ≤ endIndex ∧ 8 * next.index + state.bitCount = 8 * state.index + next.bitCount := by
  induction fuel generalizing state with
  | zero => exact ⟨inBounds, rfl⟩
  | succ fuel ih =>
    simp only [refill]
    split
    · rename_i h
      have step := ih (appendByte state (byteAt state.index)) (by simp [appendByte]; omega)
      change _ ∧ 8 * (refill byteAt endIndex count (appendByte state (byteAt state.index)) fuel).index
        + state.bitCount = 8 * state.index +
          (refill byteAt endIndex count (appendByte state (byteAt state.index)) fuel).bitCount
      have position := step.2
      change _ + (state.bitCount + 8) = 8 * (state.index + 1) + _ at position
      exact ⟨step.1, by omega⟩
    · exact ⟨inBounds, rfl⟩

theorem refill_reaches_width_or_end (byteAt : Nat → UInt8) (endIndex count fuel : Nat)
    (state : State) (availableFuel : count ≤ state.bitCount + 8 * fuel) :
    let next := refill byteAt endIndex count state fuel
    count ≤ next.bitCount ∨ endIndex ≤ next.index := by
  induction fuel generalizing state with
  | zero =>
    exact Or.inl (show count ≤ state.bitCount by omega)
  | succ fuel ih =>
    simp only [refill]
    split
    · exact ih _ (by simp [appendByte]; omega)
    · omega

theorem consume_advances_position (state : State) (count : Nat) (available : count ≤ state.bitCount)
    (width : count ≤ 32) :
    let next := consume state count
    next.index = state.index ∧ next.bitCount + count = state.bitCount ∧
      next.buffer.toNat = state.buffer.toNat / 2 ^ count := by
  have h64 : count < 64 := by omega
  have hc : count < UInt64.size := by change count < 2 ^ 64; omega
  simp [consume, Nat.sub_add_cancel available, Nat.mod_eq_of_lt hc, Nat.mod_eq_of_lt h64,
    Nat.shiftRight_eq_div_pow]

end ParserProofs.DeflateBitReader

end
