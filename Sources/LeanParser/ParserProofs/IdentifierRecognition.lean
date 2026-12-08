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

private structure KeywordEntry where
  spelling : String
  code : UInt8
  allowsLabelName : Bool

private def keywordEntries : List KeywordEntry := [
  ⟨"as", 1, false⟩, ⟨"break", 2, false⟩, ⟨"class", 3, false⟩,
  ⟨"catch", 4, true⟩, ⟨"continue", 5, false⟩, ⟨"data", 6, true⟩,
  ⟨"do", 7, false⟩, ⟨"else", 8, false⟩, ⟨"false", 9, false⟩,
  ⟨"dynamic", 10, true⟩, ⟨"enum", 11, true⟩, ⟨"external", 12, true⟩,
  ⟨"for", 13, false⟩, ⟨"fun", 14, false⟩, ⟨"if", 15, false⟩,
  ⟨"infix", 16, true⟩, ⟨"in", 17, false⟩, ⟨"is", 18, false⟩,
  ⟨"import", 19, true⟩, ⟨"interface", 20, false⟩, ⟨"finally", 21, true⟩,
  ⟨"null", 22, false⟩, ⟨"operator", 23, true⟩, ⟨"object", 24, false⟩,
  ⟨"package", 25, false⟩, ⟨"return", 26, false⟩, ⟨"super", 27, false⟩,
  ⟨"this", 28, false⟩, ⟨"typealias", 29, false⟩, ⟨"throw", 30, false⟩,
  ⟨"true", 31, false⟩, ⟨"try", 32, false⟩, ⟨"val", 33, false⟩,
  ⟨"var", 34, false⟩, ⟨"while", 35, false⟩, ⟨"when", 36, false⟩,
  ⟨"sealed", 37, true⟩, ⟨"inner", 38, true⟩, ⟨"reified", 39, true⟩,
  ⟨"open", 40, true⟩, ⟨"private", 41, true⟩, ⟨"public", 42, true⟩,
  ⟨"protected", 43, true⟩, ⟨"internal", 44, true⟩, ⟨"override", 45, true⟩,
  ⟨"final", 46, true⟩, ⟨"abstract", 47, true⟩, ⟨"suspend", 48, true⟩,
  ⟨"inline", 49, true⟩, ⟨"expect", 50, true⟩, ⟨"actual", 51, true⟩,
  ⟨"constructor", 52, true⟩, ⟨"companion", 53, true⟩, ⟨"annotation", 54, true⟩,
  ⟨"const", 55, true⟩, ⟨"crossinline", 56, true⟩, ⟨"lateinit", 57, true⟩,
  ⟨"noinline", 58, true⟩, ⟨"tailrec", 59, true⟩, ⟨"vararg", 60, true⟩,
  ⟨"value", 61, true⟩, ⟨"by", 128, true⟩, ⟨"get", 129, true⟩,
  ⟨"set", 130, true⟩, ⟨"field", 131, true⟩, ⟨"property", 132, true⟩,
  ⟨"receiver", 133, true⟩, ⟨"param", 134, true⟩, ⟨"setparam", 135, true⟩,
  ⟨"delegate", 136, true⟩, ⟨"file", 137, true⟩, ⟨"context", 138, true⟩,
  ⟨"where", 139, true⟩, ⟨"init", 140, true⟩, ⟨"out", 142, true⟩
]

private def keywords : List (String × UInt8) :=
  keywordEntries.map fun entry => (entry.spelling, entry.code)

inductive LabelNameKind where
  | identifier
  | backtickedIdentifier
  | keyword (spelling : String)
  | softKeyword (spelling : String)

def labelNameKinds : List LabelNameKind :=
  [.identifier, .backtickedIdentifier] ++
    (keywordEntries.filterMap fun entry =>
      if entry.allowsLabelName then
        some (if entry.code < 128 then .keyword entry.spelling else .softKeyword entry.spelling)
      else none) ++
    -- Swift can construct the soft token even though the lexer emits the hard token.
    [.softKeyword "constructor"]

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
