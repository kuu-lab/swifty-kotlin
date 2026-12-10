import Init.Omega
import ParserProofs.CompactMetadataRecord

set_option warningAsError true

namespace ParserProofs.CompactMetadataIndex

structure Input where
  count : Nat
  read : Nat → Nat

structure StringRange where
  start : Nat
  finish : Nat
  deriving DecidableEq, Repr

def StringRange.length (range : StringRange) : Nat := range.finish - range.start

structure ScanSuccess where
  recordCount : Nat
  stringCount : Nat
  stringBytes : Nat
  tableStart : Nat
  bodyStart : Nat
  stringRanges : List StringRange
  deriving DecidableEq, Repr

def magic : List Nat :=
  [107, 107, 108, 105, 98, 45, 109, 101, 116, 97, 100, 97, 116, 97, 45, 118, 51, 10]

def entrySize : Nat := CompactMetadataRecord.entrySize

private def matchesBytes (input : Input) (offset : Nat) : List Nat → Bool
  | [] => true
  | byte :: rest => input.read offset = byte && matchesBytes input (offset + 1) rest

private def littleEndian (input : Input) (start width : Nat) : Nat :=
  (List.range width).foldl
    (fun accumulated index => accumulated + input.read (start + index) * 256 ^ index) 0

/-- Scans the length-prefixed string table. Ranges exclude their four-byte
    length prefixes and are returned in input order. -/
def scanStrings (input : Input) (stringsEnd remaining cursor : Nat) :
    Option (List StringRange × Nat) :=
  match remaining with
  | 0 =>
    if cursor = stringsEnd then some ([], cursor) else none
  | remaining + 1 =>
    if cursor + 4 ≤ stringsEnd then
      let length := littleEndian input cursor 4
      let start := cursor + 4
      if length ≤ stringsEnd - start then
        match scanStrings input stringsEnd remaining (start + length) with
        | some (rest, endCursor) =>
          some ({ start := start, finish := start + length } :: rest, endCursor)
        | none => none
      else none
    else none

private def scanStringsRev (input : Input) (stringsEnd : Nat) (remaining cursor : Nat)
    (acc : List StringRange) : Option (List StringRange × Nat) :=
  match remaining with
  | 0 => if cursor = stringsEnd then some (acc.reverse, cursor) else none
  | remaining + 1 =>
    if cursor + 4 ≤ stringsEnd then
      let length := littleEndian input cursor 4
      let start := cursor + 4
      if length ≤ stringsEnd - start then
        let finish := start + length
        scanStringsRev input stringsEnd remaining finish ({ start, finish } :: acc)
      else none
    else none

private theorem scanStringsRev_eq (input : Input) (stringsEnd remaining cursor : Nat)
    (acc : List StringRange) :
    scanStringsRev input stringsEnd remaining cursor acc =
      (scanStrings input stringsEnd remaining cursor).map (fun (ranges, endCursor) =>
        (acc.reverse ++ ranges, endCursor)) := by
  induction remaining generalizing cursor acc with
  | zero => simp [scanStringsRev, scanStrings]
  | succ remaining ih =>
    by_cases prefixFits : cursor + 4 ≤ stringsEnd
    · by_cases lengthFits : littleEndian input cursor 4 ≤ stringsEnd - (cursor + 4)
      · simp only [scanStringsRev, scanStrings, prefixFits, lengthFits, ↓reduceIte, ih]
        cases scanned : scanStrings input stringsEnd remaining (cursor + 4 + littleEndian input cursor 4)
        · simp [scanned]
        · rename_i tail
          cases tail
          simp [scanned, List.reverse_cons, List.append_assoc]
      · simp [scanStringsRev, scanStrings, prefixFits, lengthFits]
    · simp [scanStringsRev, scanStrings, prefixFits]

private def scanStringsTR (input : Input) (stringsEnd remaining cursor : Nat) :
    Option (List StringRange × Nat) :=
  scanStringsRev input stringsEnd remaining cursor []

@[csimp] private theorem scanStrings_eq_scanStringsTR : @scanStrings = @scanStringsTR := by
  funext input stringsEnd remaining cursor
  rw [scanStringsTR, scanStringsRev_eq]
  cases scanStrings input stringsEnd remaining cursor
  · rfl
  · rename_i result
    cases result
    rfl

/-- Scans the compact v3 index header and string table. `tableStart` is the
    first 80-byte record and `bodyStart` is the first metadata body byte. -/
def scan (input : Input) : Option ScanSuccess :=
  let headerSize := magic.length
  if input.count < headerSize + 16 then none
  else if matchesBytes input 0 magic then
    let recordCount := littleEndian input headerSize 4
    let stringCount := littleEndian input (headerSize + 4) 4
    let stringBytes := littleEndian input (headerSize + 8) 4
    let width := littleEndian input (headerSize + 12) 4
    let cursor := headerSize + 16
    if width ≠ entrySize then none
    else if stringBytes > input.count - cursor then none
    else if stringCount = 0 then none
    else if stringBytes / 4 < stringCount then none
    else if (input.count - cursor - stringBytes) / entrySize < recordCount then none
    else
      let stringsEnd := cursor + stringBytes
      match scanStrings input stringsEnd stringCount cursor with
      | none => none
      | some (ranges, endCursor) =>
        if endCursor = stringsEnd then
          some {
            recordCount := recordCount
            stringCount := stringCount
            stringBytes := stringBytes
            tableStart := stringsEnd
            bodyStart := stringsEnd + recordCount * entrySize
            stringRanges := ranges
          }
        else none
  else none

private theorem scanStrings_success_properties (input : Input) (stringsEnd : Nat) :
    ∀ {remaining cursor ranges endCursor},
      scanStrings input stringsEnd remaining cursor = some (ranges, endCursor) →
      cursor ≤ endCursor ∧ endCursor = stringsEnd ∧ ranges.length = remaining ∧
      (∀ range ∈ ranges, cursor ≤ range.start ∧ range.start ≤ range.finish ∧ range.finish ≤ stringsEnd) ∧
      endCursor = cursor + 4 * remaining + (ranges.map StringRange.length).sum := by
  intro remaining
  induction remaining with
  | zero =>
    intro cursor ranges endCursor success
    rw [scanStrings] at success
    split at success
    · rename_i atEnd
      simp at success
      obtain ⟨rangesEmpty, endIsCursor⟩ := success
      subst ranges
      subst endCursor
      exact ⟨Nat.le_refl _, atEnd, rfl, by simp, by simp⟩
    · contradiction
  | succ remaining ih =>
    intro cursor ranges endCursor success
    rw [scanStrings] at success
    split at success
    · rename_i lengthFieldFits
      dsimp at success
      split at success
      · rename_i stringFits
        cases scanned : scanStrings input stringsEnd remaining (cursor + 4 + littleEndian input cursor 4) with
        | none => simp [scanned] at success
        | some result =>
          obtain ⟨rest, tailEnd⟩ := result
          simp [scanned] at success
          obtain ⟨rangesEquality, endEquality⟩ := success
          subst ranges
          subst endCursor
          have tailProperties := ih scanned
          obtain ⟨tailCursorBound, tailEndIsEnd, tailLength, tailBounded, tailConsumption⟩ := tailProperties
          let length := littleEndian input cursor 4
          have startFits : cursor + 4 ≤ stringsEnd := lengthFieldFits
          have stringEndFits : cursor + 4 + length ≤ stringsEnd := by
            dsimp [length]
            omega
          constructor
          · omega
          constructor
          · exact tailEndIsEnd
          constructor
          · simp [tailLength]
          constructor
          · intro range member
            simp at member
            rcases member with rfl | tailMember
            · constructor
              · exact Nat.le_add_right cursor 4
              constructor
              · exact Nat.le_add_right (cursor + 4) length
              · exact stringEndFits
            · obtain ⟨lower, ordered, upper⟩ := tailBounded range tailMember
              constructor
              · omega
              constructor
              · exact ordered
              · exact upper
          · simp [StringRange.length, tailConsumption]
            omega
      · contradiction
    · contradiction

theorem scan_success_properties (input : Input) (result : ScanSuccess)
    (success : scan input = some result) :
    result.tableStart + result.recordCount * entrySize = result.bodyStart ∧
    result.bodyStart ≤ input.count ∧
    result.stringRanges.length = result.stringCount ∧
    (∀ range ∈ result.stringRanges,
      range.start ≤ range.finish ∧ range.finish ≤ input.count) ∧
    (result.stringRanges.map StringRange.length).sum + 4 * result.stringCount = result.stringBytes := by
  unfold scan at success
  dsimp at success
  split at success
  · contradiction
  · split at success
    · rename_i magicMatched
      split at success
      · contradiction
      · rename_i widthMatches
        split at success
        · contradiction
        · rename_i stringBytesFits
          split at success
          · contradiction
          · rename_i stringCountNonzero
            split at success
            · contradiction
            · rename_i stringCountFits
              split at success
              · contradiction
              · rename_i recordCountFits
                cases scanned : scanStrings input (magic.length + 16 + littleEndian input (magic.length + 8) 4)
                  (littleEndian input (magic.length + 4) 4) (magic.length + 16) with
                | none => simp [scanned] at success
                | some scanResult =>
                  obtain ⟨ranges, endCursor⟩ := scanResult
                  simp [scanned] at success
                  obtain ⟨endExact, resultEquality⟩ := success
                  subst result
                  dsimp
                  have properties := scanStrings_success_properties input
                    (magic.length + 16 + littleEndian input (magic.length + 8) 4) scanned
                  obtain ⟨cursorBound, endIsStringsEnd, rangeCount, bounded, consumption⟩ := properties
                  let cursor := magic.length + 16
                  let stringBytes := littleEndian input (magic.length + 8) 4
                  let stringCount := littleEndian input (magic.length + 4) 4
                  let recordCount := littleEndian input magic.length 4
                  have tableEnd : magic.length + 16 + littleEndian input (magic.length + 8) 4 +
                      littleEndian input magic.length 4 * entrySize ≤ input.count := by
                    have recordLe : littleEndian input magic.length 4 ≤
                        (input.count - (magic.length + 16) - littleEndian input (magic.length + 8) 4) / entrySize := by
                      exact Nat.le_of_not_lt recordCountFits
                    have division : littleEndian input magic.length 4 * entrySize ≤
                        input.count - (magic.length + 16) - littleEndian input (magic.length + 8) 4 := by
                      exact (Nat.le_div_iff_mul_le (by decide : 0 < entrySize)).1 recordLe
                    omega
                  constructor
                  · rfl
                  constructor
                  · exact tableEnd
                  constructor
                  · exact rangeCount
                  constructor
                  · intro range member
                    obtain ⟨lower, ordered, upper⟩ := bounded range member
                    constructor
                    · exact ordered
                    · omega
                  · omega
    · contradiction

end ParserProofs.CompactMetadataIndex
