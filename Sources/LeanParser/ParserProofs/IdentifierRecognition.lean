set_option warningAsError true

namespace IdentifierRecognition

@[inline] def isContinue (byte : UInt8) : Bool :=
  byte == 0x5F || (0x41 ≤ byte && byte ≤ 0x5A) ||
    (0x61 ≤ byte && byte ≤ 0x7A) || byte ≥ 0x80 ||
    (0x30 ≤ byte && byte ≤ 0x39)

@[specialize]
def scanEnd (read : Nat → UInt8) (cursor : Nat) : Nat → Nat
  | 0 => cursor
  | fuel + 1 =>
    if isContinue (read cursor) then scanEnd read (cursor + 1) fuel else cursor

theorem scanEnd_stopsAtFirstNonIdentifier (read : Nat → UInt8) (start fuel : Nat) :
    let stop := scanEnd read start fuel
    start ≤ stop ∧ stop ≤ start + fuel ∧
    (∀ index, start ≤ index → index < stop → isContinue (read index) = true) ∧
    (stop < start + fuel → isContinue (read stop) = false) := by
  induction fuel generalizing start with
  | zero => simp [scanEnd] <;> omega
  | succ fuel ih =>
    cases h : isContinue (read start)
    · simp [scanEnd, h] <;> omega
    · rw [scanEnd, if_pos h]
      obtain ⟨lower, upper, consumed, stopped⟩ := ih (start + 1)
      refine ⟨by omega, by omega, ?_, fun beforeEnd => stopped (by omega)⟩
      intro index atOrAfterStart beforeStop
      by_cases atStart : index = start
      · simpa [atStart] using h
      · exact consumed index (by omega) beforeStop

private def keywords : List (String × UInt8) := [
  ("as", 1), ("break", 2), ("class", 3), ("catch", 4), ("continue", 5),
  ("data", 6), ("do", 7), ("else", 8), ("false", 9), ("dynamic", 10),
  ("enum", 11), ("external", 12), ("for", 13), ("fun", 14), ("if", 15),
  ("infix", 16), ("in", 17), ("is", 18), ("import", 19), ("interface", 20),
  ("finally", 21), ("null", 22), ("operator", 23), ("object", 24), ("package", 25),
  ("return", 26), ("super", 27), ("this", 28), ("typealias", 29), ("throw", 30),
  ("true", 31), ("try", 32), ("val", 33), ("var", 34), ("while", 35),
  ("when", 36), ("sealed", 37), ("inner", 38), ("reified", 39), ("open", 40),
  ("private", 41), ("public", 42), ("protected", 43), ("internal", 44), ("override", 45),
  ("final", 46), ("abstract", 47), ("suspend", 48), ("inline", 49), ("expect", 50),
  ("actual", 51), ("constructor", 52), ("companion", 53), ("annotation", 54), ("const", 55),
  ("crossinline", 56), ("lateinit", 57), ("noinline", 58), ("tailrec", 59), ("vararg", 60),
  ("value", 61), ("by", 128), ("get", 129), ("set", 130), ("field", 131),
  ("property", 132), ("receiver", 133), ("param", 134), ("setparam", 135), ("delegate", 136),
  ("file", 137), ("context", 138), ("where", 139), ("init", 140), ("out", 142)
]

def mightBeKeyword (width : Nat) : Bool :=
  2 ≤ width && width ≤ 11

private def bucket (word : String) : Fin 128 :=
  ⟨((hash word) % 128).toNat, UInt64.toNat_mod_lt _ (by decide)⟩

private def keywordBuckets : Array (List (String × UInt8)) :=
  Array.ofFn fun index : Fin 128 => keywords.filter fun entry => bucket entry.1 == index

private theorem bucketInBounds (word : String) : (bucket word).val < keywordBuckets.size := by
  simp [keywordBuckets]

private def matchSpelling (word : @& String) : List (String × UInt8) → UInt8
  | [] => 0
  | entry :: rest => if entry.1 == word then entry.2 else matchSpelling word rest

def classify (word : @& String) : UInt8 :=
  matchSpelling word (keywordBuckets[(bucket word).val]'(bucketInBounds word))

private theorem matchSpelling_eq_find (word : String) (entries : List (String × UInt8)) :
    matchSpelling word entries = ((entries.find? (fun entry => entry.1 == word)).map Prod.snd).getD 0 := by
  induction entries with
  | nil => rfl
  | cons entry rest ih =>
    cases h : entry.1 == word <;> simp [matchSpelling, List.find?_cons, h, ih]

private theorem matchesInBucket (word : String) (entries : List (String × UInt8)) :
    (entries.filter fun entry => bucket entry.1 == bucket word).find? (fun entry => entry.1 == word) =
      entries.find? (fun entry => entry.1 == word) := by
  induction entries with
  | nil => rfl
  | cons entry rest ih =>
    cases h : entry.1 == word
    · simp only [List.filter_cons, List.find?_cons, h]
      split
      · simp only [List.find?_cons, h, ih]
      · exact ih
    · have eq := (beq_iff_eq.mp h : entry.1 = word)
      simp only [List.filter_cons, eq, beq_self_eq_true, ↓reduceIte, List.find?_cons]

theorem classify_eq_firstExactMatch (word : String) :
    classify word = ((keywords.find? (fun entry => entry.1 == word)).map Prod.snd).getD 0 := by
  unfold classify
  simp only [matchSpelling_eq_find, keywordBuckets, Array.getElem_ofFn, matchesInBucket]

private theorem keywordCodesNonzero : keywords.all (fun entry => entry.2 != 0) = true := by
  decide

theorem classify_isKeyword_iff_exactSpelling (word : String) :
    classify word ≠ 0 ↔ word ∈ keywords.map Prod.fst := by
  have found : (keywords.find? (fun entry => entry.1 == word)).isSome ↔ word ∈ keywords.map Prod.fst := by
    simp only [List.find?_isSome, beq_iff_eq, List.mem_map]
  rw [classify_eq_firstExactMatch, ← found]
  cases h : keywords.find? (fun entry => entry.1 == word) with
  | none => simp
  | some entry =>
    have member := List.mem_of_find?_eq_some h
    have nonzero := List.all_eq_true.mp keywordCodesNonzero entry member
    simpa using nonzero

theorem keywordWidths :
    keywords.all (fun entry => mightBeKeyword entry.1.utf8ByteSize) = true := by
  decide

theorem classifiedWidth (word : String) (matched : classify word ≠ 0) :
    mightBeKeyword word.utf8ByteSize = true := by
  obtain ⟨entry, member, rfl⟩ :=
    List.mem_map.mp ((classify_isKeyword_iff_exactSpelling word).mp matched)
  exact List.all_eq_true.mp keywordWidths entry member

end IdentifierRecognition
