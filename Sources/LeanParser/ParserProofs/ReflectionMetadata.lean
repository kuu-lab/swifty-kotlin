import Init.Omega
import ParserProofs.CompactMetadataRecord
import Std.Data.HashMap
import Std.Data.HashMap.Lemmas
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.ReflectionMetadataSerialization

def rmMagic : Nat := 0x4D524B4B
def rmVersion : Nat := 1
def rmSentinel : Nat := 0xFFFFFFFF
def rmHeaderSize : Nat := 16
def rmRecordSize : Nat := 24
def rmDot : UInt8 := 0x2E

def rmLE16 (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value % 256), UInt8.ofNat ((value / 256) % 256)]

def rmLE32 (value : Nat) : List UInt8 :=
  [UInt8.ofNat (value % 256),
   UInt8.ofNat ((value / 256) % 256),
   UInt8.ofNat ((value / 65536) % 256),
   UInt8.ofNat ((value / 16777216) % 256)]

structure RMInputRecord where
  kind : Nat
  flagBits : Nat
  arityNegative : Bool
  arityMagnitude : Nat
  fieldCountPresent : Bool
  fieldCountNegative : Bool
  fieldCountMagnitude : Nat
  instanceSizePresent : Bool
  instanceSizeNegative : Bool
  instanceSizeMagnitude : Nat
  superPresent : Bool
  fqLen : Nat
  superLen : Nat
  fqName : List UInt8
  superName : List UInt8
  deriving Repr, DecidableEq

private def rmByteAt (bytes : List UInt8) (index : Nat) : UInt8 :=
  bytes.getD index 0

private def rmLE32At (bytes : List UInt8) (offset : Nat) : Nat :=
  (rmByteAt bytes offset).toNat +
  (rmByteAt bytes (offset + 1)).toNat * 256 +
  (rmByteAt bytes (offset + 2)).toNat * 65536 +
  (rmByteAt bytes (offset + 3)).toNat * 16777216

private def rmLE64At (bytes : List UInt8) (offset : Nat) : Nat :=
  (rmByteAt bytes offset).toNat +
  (rmByteAt bytes (offset + 1)).toNat * 256 +
  (rmByteAt bytes (offset + 2)).toNat * 65536 +
  (rmByteAt bytes (offset + 3)).toNat * 16777216 +
  (rmByteAt bytes (offset + 4)).toNat * 4294967296 +
  (rmByteAt bytes (offset + 5)).toNat * 1099511627776 +
  (rmByteAt bytes (offset + 6)).toNat * 281474976710656 +
  (rmByteAt bytes (offset + 7)).toNat * 72057594037927936

private def rmBoolAt (bytes : List UInt8) (index : Nat) : Bool :=
  rmByteAt bytes index != 0

private def rmParseRecord (bytes : List UInt8) (remaining : Nat) : Option (RMInputRecord × Nat) :=
  if remaining < 40 then
    none
  else
    let kind := (rmByteAt bytes 0).toNat
    let flags := (rmByteAt bytes 1).toNat
    let arityNegative := rmBoolAt bytes 2
    let arityMagnitude := rmLE64At bytes 3
    let fieldCountPresent := rmBoolAt bytes 11
    let fieldCountNegative := rmBoolAt bytes 12
    let fieldCountMagnitude := rmLE64At bytes 13
    let instanceSizePresent := rmBoolAt bytes 21
    let instanceSizeNegative := rmBoolAt bytes 22
    let instanceSizeMagnitude := rmLE64At bytes 23
    let superPresent := rmBoolAt bytes 31
    let fqLen := rmLE32At bytes 32
    let superLen := rmLE32At bytes 36
    let superStart := 40 + fqLen
    let consumed := superStart + superLen
    if remaining < consumed then
      none
    else
      some (RMInputRecord.mk kind flags arityNegative arityMagnitude
        fieldCountPresent fieldCountNegative fieldCountMagnitude
        instanceSizePresent instanceSizeNegative instanceSizeMagnitude
        superPresent fqLen superLen
        ((bytes.drop 40).take fqLen)
        ((bytes.drop superStart).take superLen), consumed)

private def rmParseRecords : Nat → List UInt8 → Nat → List RMInputRecord → Option (List RMInputRecord)
  | 0, bytes, _, reversed =>
      if bytes.isEmpty then some reversed.reverse else none
  | count + 1, bytes, remaining, reversed =>
      match rmParseRecord bytes remaining with
      | none => none
      | some (record, consumed) =>
          rmParseRecords count (bytes.drop consumed) (remaining - consumed) (record :: reversed)

def rmParseInput (recordCount : Nat) (bytes : List UInt8) : Option (List RMInputRecord) :=
  rmParseRecords recordCount bytes bytes.length []

private noncomputable def rmParseRecordsReference :
    Nat → List UInt8 → List RMInputRecord → Option (List RMInputRecord)
  | 0, bytes, reversed =>
      if bytes.isEmpty then some reversed.reverse else none
  | count + 1, bytes, reversed =>
      match rmParseRecord bytes bytes.length with
      | none => none
      | some (record, consumed) =>
          rmParseRecordsReference count (bytes.drop consumed) (record :: reversed)

private theorem rmParseRecords_eq_reference (count : Nat) (bytes : List UInt8)
    (reversed : List RMInputRecord) :
    rmParseRecords count bytes bytes.length reversed = rmParseRecordsReference count bytes reversed := by
  induction count generalizing bytes reversed with
  | zero => rfl
  | succ count ih =>
      simp only [rmParseRecords, rmParseRecordsReference]
      split
      · rfl
      · rw [← List.length_drop, ih]

/-- Swift's `split(separator: ".")` omits empty components. The scan keeps the
current component reversed and only reinstates non-empty pieces below. -/
private def rmSplitDotLoop : List UInt8 → List UInt8 → List (List UInt8) → List (List UInt8)
  | [], current, reversedComponents => (current.reverse :: reversedComponents).reverse
  | byte :: rest, current, reversedComponents =>
      if byte == rmDot then
        rmSplitDotLoop rest [] (current.reverse :: reversedComponents)
      else
        rmSplitDotLoop rest (byte :: current) reversedComponents

def rmSimpleName (fqName : List UInt8) : List UInt8 :=
  let components := (rmSplitDotLoop fqName [] []).filter fun component => !component.isEmpty
  match components.getLast? with
  | some simple => simple
  | none => fqName

private def rmFindIndex (needle : List UInt8) : List (List UInt8) → Nat → Option Nat
  | [], _ => none
  | candidate :: rest, index =>
      if candidate == needle then some index
      else rmFindIndex needle rest (index + 1)

structure RMInternState where
  indices : Std.HashMap (List UInt8) Nat := {}
  strings : Array (List UInt8) := #[]

def rmIntern (bytes : List UInt8) (state : RMInternState) : Nat × RMInternState :=
  match state.indices[bytes]? with
  | some index => (index, state)
  | none =>
      let index := state.strings.size
      (index, ⟨state.indices.insert bytes index, state.strings.push bytes⟩)

structure RMInternedRecord where
  kind : Nat
  flags : Nat
  arity : Nat
  fqNameIndex : Nat
  simpleNameIndex : Nat
  superNameIndex : Nat
  fieldCount : Nat
  instanceSizeWords : Nat
  deriving Repr, DecidableEq

def rmSaturate (negative : Bool) (magnitude maximum : Nat) : Nat :=
  if negative then 0 else min magnitude maximum

private def rmFlag (bits bit : Nat) : Bool :=
  (bits / 2 ^ bit) % 2 == 1

def rmEncodeFlags (bits : Nat) : Nat :=
  (if rmFlag bits 0 then 1 else 0) +
  (if rmFlag bits 1 then 2 else 0) +
  (if rmFlag bits 2 then 4 else 0) +
  (if rmFlag bits 3 then 8 else 0) +
  (if rmFlag bits 4 then 16 else 0)

def rmInternOne (record : RMInputRecord) (state : RMInternState) : RMInternedRecord × RMInternState :=
  let simpleName := rmSimpleName record.fqName
  let (fqNameIndex, state) := rmIntern record.fqName state
  let (simpleNameIndex, state) := rmIntern simpleName state
  let (superNameIndex, state) :=
    if record.superPresent then rmIntern record.superName state else (rmSentinel, state)
  let unsignedArity := rmSaturate record.arityNegative record.arityMagnitude 65535
  let fieldCount :=
    if record.fieldCountPresent then
      rmSaturate record.fieldCountNegative record.fieldCountMagnitude 4294967295
    else rmSentinel
  let instanceSize :=
    if record.instanceSizePresent then
      rmSaturate record.instanceSizeNegative record.instanceSizeMagnitude 4294967295
    else rmSentinel
  (⟨record.kind, rmEncodeFlags record.flagBits, unsignedArity, fqNameIndex, simpleNameIndex,
    superNameIndex, fieldCount, instanceSize⟩, state)

private def rmInternRecords : List RMInputRecord → RMInternState → List RMInternedRecord →
    List RMInternedRecord × RMInternState
  | [], state, reversed => (reversed.reverse, state)
  | record :: rest, state, reversed =>
      let (interned, nextState) := rmInternOne record state
      rmInternRecords rest nextState (interned :: reversed)

def rmEncodeRecord (record : RMInternedRecord) : List UInt8 :=
  [UInt8.ofNat record.kind, UInt8.ofNat record.flags] ++
  rmLE16 record.arity ++
  rmLE32 record.fqNameIndex ++
  rmLE32 record.simpleNameIndex ++
  rmLE32 record.superNameIndex ++
  rmLE32 record.fieldCount ++
  rmLE32 record.instanceSizeWords

def rmEncodeStringEntry (bytes : List UInt8) : List UInt8 :=
  rmLE32 bytes.length ++ bytes

def rmStringTableBytes (strings : List (List UInt8)) : List UInt8 :=
  rmLE32 strings.length ++ strings.flatMap rmEncodeStringEntry

def rmHeaderBytes (recordCount : Nat) : List UInt8 :=
  rmLE32 rmMagic ++ rmLE32 rmVersion ++ rmLE32 recordCount ++
    rmLE32 (rmHeaderSize + rmRecordSize * recordCount)

def rmSerializeInterned (records : List RMInternedRecord) (strings : List (List UInt8)) : List UInt8 :=
  rmHeaderBytes records.length ++ records.flatMap rmEncodeRecord ++ rmStringTableBytes strings

def rmSerialize (records : List RMInputRecord) : List UInt8 :=
  let (interned, state) := rmInternRecords records {} []
  rmSerializeInterned interned state.strings.toList

theorem rmFindIndex_some_bounds (needle : List UInt8) :
    ∀ (strings : List (List UInt8)) (start index : Nat),
      rmFindIndex needle strings start = some index →
        start ≤ index ∧ index < start + strings.length := by
  intro strings
  induction strings with
  | nil =>
      intro start index found
      simp [rmFindIndex] at found
  | cons candidate rest ih =>
      intro start index found
      rw [rmFindIndex] at found
      split at found
      · injection found with same
        subst index
        have lengthPositive : 0 < (candidate :: rest).length := by simp
        omega
      · have bounds := ih (start + 1) index found
        have lengthEq : (candidate :: rest).length = rest.length + 1 := rfl
        omega

private theorem rmFindIndex_append (needle bytes : List UInt8) (strings : List (List UInt8))
    (start : Nat) :
    rmFindIndex needle (strings ++ [bytes]) start =
      (rmFindIndex needle strings start).or
        (if bytes == needle then some (start + strings.length) else none) := by
  induction strings generalizing start with
  | nil => simp [rmFindIndex]
  | cons candidate rest ih =>
      simp only [List.cons_append, rmFindIndex]
      split
      · rfl
      · rw [ih]
        simp [Nat.add_assoc, Nat.add_comm 1 rest.length]

def RMInternState.Valid (state : RMInternState) : Prop :=
  ∀ bytes, state.indices[bytes]? = rmFindIndex bytes state.strings.toList 0

theorem rmIntern_empty_valid : RMInternState.Valid {} := by
  intro bytes
  simp [rmFindIndex]

theorem rmIntern_valid (bytes : List UInt8) (state : RMInternState)
    (valid : state.Valid) : (rmIntern bytes state).2.Valid := by
  cases found : state.indices[bytes]? with
  | some index => simpa [rmIntern, found] using valid
  | none =>
      intro needle
      simp only [rmIntern, found, Std.HashMap.getElem?_insert, Array.push_toList, rmFindIndex_append,
        ← valid needle, Nat.zero_add, Array.length_toList]
      by_cases equal : bytes = needle
      · subst needle
        simp [found]
      · simp [equal]

theorem rmIntern_result_in_table (bytes : List UInt8) (state : RMInternState)
    (valid : state.Valid) : (rmIntern bytes state).1 < (rmIntern bytes state).2.strings.size := by
  cases found : state.indices[bytes]? with
  | some index =>
      have bounds := rmFindIndex_some_bounds bytes state.strings.toList 0 index
        ((valid bytes).symm.trans found)
      simpa [rmIntern, found] using bounds.2
  | none => simp [rmIntern, found]

theorem rmIntern_reuses_existing (bytes : List UInt8) (state : RMInternState) (index : Nat)
    (valid : state.Valid) (found : rmFindIndex bytes state.strings.toList 0 = some index) :
    (rmIntern bytes state).1 = index ∧ (rmIntern bytes state).2 = state := by
  simp [rmIntern, valid bytes, found]

theorem rmIntern_new_is_first_append_order (bytes : List UInt8) (state : RMInternState)
    (valid : state.Valid) (missing : rmFindIndex bytes state.strings.toList 0 = none) :
    (rmIntern bytes state).1 = state.strings.size ∧
      (rmIntern bytes state).2.strings.toList = state.strings.toList ++ [bytes] := by
  simp [rmIntern, valid bytes, missing]

theorem rmSaturate_negative (magnitude maximum : Nat) :
    rmSaturate true magnitude maximum = 0 := rfl

theorem rmSaturate_positive (magnitude maximum : Nat) :
    rmSaturate false magnitude maximum = min magnitude maximum := rfl

theorem rmHeaderBytes_length (recordCount : Nat) :
    (rmHeaderBytes recordCount).length = rmHeaderSize := rfl

private def rmUtf8 (text : String) : List UInt8 := text.toUTF8.toList

theorem rmSimpleName_swift_split_examples :
    rmSimpleName (rmUtf8 "com.example.pkg.MyClass") = rmUtf8 "MyClass" ∧
    rmSimpleName (rmUtf8 "main") = rmUtf8 "main" ∧
    rmSimpleName (rmUtf8 "foo.") = rmUtf8 "foo" ∧
    rmSimpleName (rmUtf8 "...") = rmUtf8 "..." := by
  native_decide

theorem rmSerialization_layout_instance :
    let records := [
      ⟨1, 1, 2, 0, 1, rmSentinel, 3, 4⟩,
      ⟨7, 24, 65535, 0, 1, rmSentinel, rmSentinel, rmSentinel⟩]
    let strings := [rmUtf8 "test.Foo", rmUtf8 "Foo"]
    let serialized := rmSerializeInterned records strings
    serialized.take 16 = rmHeaderBytes 2 ∧
    (serialized.drop 12).take 4 = rmLE32 (16 + 24 * 2) ∧
    records.all (fun record =>
      record.fqNameIndex < strings.length &&
      record.simpleNameIndex < strings.length &&
      (record.superNameIndex == rmSentinel || record.superNameIndex < strings.length)) := by
  native_decide

theorem rmSaturation_and_sentinel_instances :
    rmSaturate false 100000 65535 = 65535 ∧
    rmSaturate true 3 65535 = 0 ∧
    rmSentinel = 4294967295 := by
  native_decide

end ParserProofs.ReflectionMetadataSerialization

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

namespace ParserProofs.CompactIndexScalarCodec

structure Bytes where
  b0 : UInt8
  b1 : UInt8
  b2 : UInt8
  b3 : UInt8
  b4 : UInt8
  b5 : UInt8
  b6 : UInt8
  b7 : UInt8

def encode (bits : UInt64) : Bytes :=
  ⟨bits.toUInt8, (bits >>> 8).toUInt8, (bits >>> 16).toUInt8, (bits >>> 24).toUInt8,
    (bits >>> 32).toUInt8, (bits >>> 40).toUInt8, (bits >>> 48).toUInt8, (bits >>> 56).toUInt8⟩

def decode (bytes : Bytes) : UInt64 :=
  bytes.b0.toUInt64 ||| (bytes.b1.toUInt64 <<< 8) ||| (bytes.b2.toUInt64 <<< 16) |||
    (bytes.b3.toUInt64 <<< 24) ||| (bytes.b4.toUInt64 <<< 32) ||| (bytes.b5.toUInt64 <<< 40) |||
    (bytes.b6.toUInt64 <<< 48) ||| (bytes.b7.toUInt64 <<< 56)

end ParserProofs.CompactIndexScalarCodec

set_option warningAsError true

namespace ParserProofs.KClassAncestorRegistration

/-- Runtime type-token bases use the low byte. Only nominal tokens may be
expanded through a direct supertype edge. -/
def nominalBase : UInt64 := 6
def baseMask : UInt64 := 0xff

def isNominalToken (token : UInt64) : Bool :=
  (token &&& baseMask) == nominalBase

structure Edge where
  symbol : Nat
  token : UInt64
  deriving Repr, DecidableEq

structure ClassNode where
  symbol : Nat
  valid : Bool
  isSealed : Bool
  directSupertypes : List Edge
  sealedSubclasses : List Edge
  deriving Repr, DecidableEq

inductive RootMode where
  | fullVisit
  | transitiveOnly
  deriving Repr, DecidableEq

/-- The event stream is a traversal script. `enter`/`exit` delimit the same
recursive activation that the former Swift lowering used, so a sealed-edge
registration can use the parent and child activation tokens in the original
side-effect order. -/
inductive Event where
  | enter (symbol : Nat)
  | exit
  | token (symbol : Nat)
  | preMetadata (symbol : Nat)
  | postMetadata (symbol : Nat)
  | sealedEdge (parent child : Nat)
  deriving Repr, DecidableEq

inductive Task where
  | visit (symbol : Nat)
  | superEdges (owner : Nat) (edges : List Edge)
  | sealedEdges (owner : Nat) (edges : List Edge)
  | registerSealedEdge (parent child : Nat)
  | finish (symbol : Nat)
  deriving Repr, DecidableEq

structure MachineState where
  visited : List Nat
  stack : List Task
  eventsRev : List Event
  deriving Repr, DecidableEq

inductive MachineOutcome where
  | complete (events : List Event) (visited : List Nat)
  | needsSymbol (symbol : Nat)
  | fuelExhausted
  deriving Repr, DecidableEq

def emit (event : Event) (state : MachineState) : MachineState :=
  { state with eventsRev := event :: state.eventsRev }

def findNode (nodes : List ClassNode) (symbol : Nat) : Option ClassNode :=
  nodes.find? (·.symbol == symbol)

private def nodeMapOf (nodes : List ClassNode) : Std.HashMap Nat ClassNode :=
  nodes.foldl (fun map node =>
    match map[node.symbol]? with
    | some _ => map
    | none => map.insert node.symbol node) {}

def run (nodes : Std.HashMap Nat ClassNode) : Nat → MachineState → Std.HashSet Nat → MachineOutcome
    | 0, _, _ => .fuelExhausted
    | fuel + 1, state, visitedSet =>
      match state.stack with
      | [] => .complete state.eventsRev.reverse state.visited
      | task :: rest =>
        match task with
        | .visit symbol =>
          let entered := emit (.enter symbol) { state with stack := rest }
          if visitedSet.contains symbol then
            run nodes fuel (emit .exit entered) visitedSet
          else
            match nodes[symbol]? with
            | none => .needsSymbol symbol
            | some node =>
              if !node.valid then
                run nodes fuel (emit .exit entered) visitedSet
              else
                let expanded := emit (.preMetadata symbol)
                  { entered with visited := symbol :: entered.visited }
                let withoutSealed := (Task.finish symbol) :: rest
                let withSealed :=
                  if node.isSealed then
                    (Task.sealedEdges symbol node.sealedSubclasses) :: withoutSealed
                  else
                    withoutSealed
                let stack := (Task.superEdges symbol node.directSupertypes) :: withSealed
                run nodes fuel { expanded with stack := stack } (visitedSet.insert symbol)
        | .superEdges owner edges =>
          match edges with
          | [] => run nodes fuel { state with stack := rest } visitedSet
          | edge :: remaining =>
            if visitedSet.contains edge.symbol || !isNominalToken edge.token then
              run nodes fuel { state with stack := (Task.superEdges owner remaining) :: rest } visitedSet
            else
              let prepared := emit (.token edge.symbol) state
              run nodes fuel
                { prepared with stack :=
                    (Task.visit edge.symbol) :: (Task.superEdges owner remaining) :: rest } visitedSet
        | .sealedEdges owner edges =>
          match edges with
          | [] => run nodes fuel { state with stack := rest } visitedSet
          | edge :: remaining =>
            let prepared := emit (.token edge.symbol) state
            run nodes fuel
              { prepared with stack :=
                  (Task.visit edge.symbol) :: (Task.registerSealedEdge owner edge.symbol) ::
                    (Task.sealedEdges owner remaining) :: rest } visitedSet
        | .registerSealedEdge parent child =>
          run nodes fuel (emit (.sealedEdge parent child) { state with stack := rest }) visitedSet
        | .finish symbol =>
          let finished := emit .exit (emit (.postMetadata symbol) { state with stack := rest })
          run nodes fuel finished visitedSet

def edgeCount (nodes : List ClassNode) : Nat :=
  nodes.foldl (fun total node =>
    total + node.directSupertypes.length + node.sealedSubclasses.length) 0

/-- A conservative step budget. Every expanded node is marked before its
children are scheduled, so valid nodes expand at most once; non-expanding
visits are still bounded by the finite edge occurrences that created them. -/
def stepBudget (nodes : List ClassNode) : Nat :=
  8 + 8 * nodes.length + 8 * edgeCount nodes

def plan (nodes : List ClassNode) (mode : RootMode) (root : Nat)
    (initialVisited : List Nat) : MachineOutcome :=
  let nodeMap := nodeMapOf nodes
  let visitedSet := Std.HashSet.ofList initialVisited
  match mode with
  | .fullVisit =>
    run nodeMap (stepBudget nodes)
      ⟨initialVisited, [Task.visit root], []⟩ visitedSet
  | .transitiveOnly =>
    match nodeMap[root]? with
    | none => .needsSymbol root
    | some node =>
      run nodeMap (stepBudget nodes)
        ⟨initialVisited, [Task.superEdges root node.directSupertypes], []⟩ visitedSet

private def nominal : UInt64 := 6
private def nonNominal : UInt64 := 3

private def edge (symbol : Nat) (token : UInt64 := nominal) : Edge :=
  ⟨symbol, token⟩

private def node (symbol : Nat) (supers : List Edge := []) (sealeds : List Edge := [])
    (valid : Bool := true) (isSealed : Bool := false) : ClassNode :=
  ⟨symbol, valid, isSealed, supers, sealeds⟩

private def diamondNodes : List ClassNode :=
  [node 1 [edge 2, edge 3], node 2 [edge 4], node 3 [edge 4], node 4]

/-- Diamond ancestry is depth-first in declared edge order. The shared base is
expanded only through the first branch; the second branch contributes no
duplicate metadata activation. -/
theorem diamond_registration_is_ordered_and_deduplicated :
    plan diamondNodes .fullVisit 1 [] =
      .complete [
        .enter 1, .preMetadata 1,
        .token 2, .enter 2, .preMetadata 2,
        .token 4, .enter 4, .preMetadata 4, .postMetadata 4, .exit,
        .postMetadata 2, .exit,
        .token 3, .enter 3, .preMetadata 3,
        .postMetadata 3, .exit,
        .postMetadata 1, .exit
      ] [3, 4, 2, 1] := by
  native_decide

private def cyclicNodes : List ClassNode :=
  [node 10 [edge 20], node 20 [] [edge 10] true true]

/-- A construction-seeded root still traverses its ancestors. When the sealed
ancestor points back to that root, the child activation is a no-op but the
sealed subclass registration is retained in its original position. -/
theorem seeded_cycle_preserves_sealed_edge_order :
    plan cyclicNodes .transitiveOnly 10 [10] =
      .complete [
        .token 20, .enter 20, .preMetadata 20,
        .token 10, .enter 10, .exit,
        .sealedEdge 20 10,
        .postMetadata 20, .exit
      ] [20, 10] := by
  native_decide

/-- Token eligibility is part of traversal, not a Swift prefilter: a
non-nominal direct supertype is skipped even when it has not been visited. -/
theorem non_nominal_supertype_is_not_expanded :
    plan [node 1 [edge 2 nonNominal, edge 3], node 2, node 3] .fullVisit 1 [] =
      .complete [
        .enter 1, .preMetadata 1,
        .token 3, .enter 3, .preMetadata 3, .postMetadata 3, .exit,
        .postMetadata 1, .exit
      ] [3, 1] := by
  native_decide

/-- Metadata activation is deduplicated, but duplicate sealed edge entries in
the source graph remain duplicate edge registrations, matching the legacy
lowering's side effects. -/
theorem duplicate_sealed_edges_keep_edge_effects_without_duplicate_metadata :
    plan [node 1 [] [edge 2, edge 2] true true, node 2] .fullVisit 1 [] =
      .complete [
        .enter 1, .preMetadata 1,
        .token 2, .enter 2, .preMetadata 2, .postMetadata 2, .exit,
        .sealedEdge 1 2,
        .token 2, .enter 2, .exit,
        .sealedEdge 1 2,
        .postMetadata 1, .exit
      ] [2, 1] := by
  native_decide


/-- The typed bridge is incremental: traversal stops at the first nominal
edge whose target node is absent and asks Swift to materialize exactly that
symbol, rather than requiring a Swift-side transitive prewalk. -/
theorem missing_nominal_supertype_requests_only_that_symbol :
    plan [node 1 [edge 2]] .fullVisit 1 [] = .needsSymbol 2 := by
  native_decide

/-- An initially visited edge is ignored before token emission, matching the
legacy `where !visited` filter even when its node is present. -/
theorem initially_visited_supertype_emits_no_token :
    plan [node 1 [edge 2], node 2] .fullVisit 1 [2] =
      .complete [.enter 1, .preMetadata 1, .postMetadata 1, .exit] [1, 2] := by
  native_decide

end ParserProofs.KClassAncestorRegistration

namespace ParserProofs.KClassSupertypes

inductive Kind where
  | enumClass
  | annotationClass
  | interface
  | other

structure Entry where
  display : String
  key : String
  enumPrefixCandidate : String
  isClass : Bool

private def anyName : String := "kotlin.Any"
private def enumName : String := "kotlin.Enum"

private def uniqueEntries (entries : List Entry) : List Entry := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut unique := #[]
  for entry in entries do
    if !entry.display.isEmpty && !seen.contains entry.key then
      seen := seen.insert entry.key
      unique := unique.push entry
  return unique.toList

def displayNames (kind : Kind) (qualifiedName simpleName : String)
    (declared : List Entry) : List String :=
  if qualifiedName == anyName then
    []
  else
    let entries := uniqueEntries declared
    let nonAny := entries.filter (·.key != anyName)
    let names := nonAny.map Entry.display
    match kind with
    | .enumClass =>
      let names := if entries.any (·.enumPrefixCandidate == enumName) then names
        else
          let arg := if qualifiedName.isEmpty then simpleName else qualifiedName
          (enumName ++ "<" ++ arg ++ ">") :: names
      if entries.any (·.key == anyName) then names ++ [anyName] else names
    | .annotationClass => ["kotlin.Annotation", anyName]
    | .interface => names ++ [anyName]
    | .other => if nonAny.any Entry.isClass then names else names ++ [anyName]

def joined (kind : Kind) (qualifiedName simpleName : String) (declared : List Entry) : String :=
  String.intercalate "|" (displayNames kind qualifiedName simpleName declared)

end ParserProofs.KClassSupertypes

namespace ParserProofs.KotlinMetadata

inductive Encoding where
  | direct
  | legacy
  deriving DecidableEq

def payload (firstChunkNonempty : Bool) (units : List Nat) : Encoding × List Nat :=
  match firstChunkNonempty, units with
  | true, 0 :: rest => (.direct, rest)
  | true, 65535 :: rest => (.legacy, rest)
  | _, _ => (.legacy, units)

def unpack7 (units : List Nat) (buffer bits : Nat) (reversed : List UInt8) : List UInt8 :=
  match units with
  | [] => reversed.reverse
  | unit :: rest =>
    let next := buffer + (((unit + 127) % 128) <<< bits)
    if bits + 7 < 8 then
      unpack7 rest next (bits + 7) reversed
    else
      unpack7 rest (next / 256) (bits + 7 - 8) (UInt8.ofNat next :: reversed)

def decode (firstChunkNonempty : Bool) (units : List Nat) (limit : Nat) : Option (List UInt8) :=
  let (encoding, data) := payload firstChunkNonempty units
  if data.length > limit then none
  else
    match encoding with
    | .direct =>
      if data.all (· < 256) then some (data.map UInt8.ofNat) else none
    | .legacy =>
      if data.all (· < 128) then some (unpack7 data 0 0 []) else none

def decodeChunks (first : List Nat) (rest : List (List Nat)) (limit : Nat) : Option (List UInt8) :=
  decode (!first.isEmpty) (first ++ rest.flatten) limit

theorem decodeChunks_split (first second : List Nat) (rest : List (List Nat)) (limit : Nat)
    (nonempty : first ≠ []) :
    decodeChunks first (second :: rest) limit = decodeChunks (first ++ second) rest limit := by
  cases first with
  | nil => contradiction
  | cons unit tail => simp [decodeChunks, List.append_assoc]

theorem decodeChunks_merge_tail (first left right : List Nat) (rest : List (List Nat)) (limit : Nat) :
    decodeChunks first (left :: right :: rest) limit =
      decodeChunks first ((left ++ right) :: rest) limit := by
  simp [decodeChunks, List.append_assoc]

theorem unpack7_terminal (buffer bits : Nat) (reversed : List UInt8) :
    unpack7 [] buffer bits reversed = reversed.reverse := rfl

theorem unpack7_length (units : List Nat) (buffer bits : Nat) (reversed : List UInt8)
    (validBits : bits < 8) :
    (unpack7 units buffer bits reversed).length = reversed.length + (bits + 7 * units.length) / 8 := by
  induction units generalizing buffer bits reversed with
  | nil => simp [unpack7, Nat.div_eq_of_lt validBits]
  | cons unit rest ih =>
    simp only [unpack7, List.length_cons]
    split
    · rename_i fits
      rw [ih _ _ _ fits]
      congr 1
      omega
    · rename_i emits
      rw [ih _ _ _ (by omega)]
      simp only [List.length_cons]
      omega

theorem decode_length {firstChunkNonempty : Bool} {units : List Nat} {limit : Nat} {bytes : List UInt8}
    (success : decode firstChunkNonempty units limit = some bytes) :
    let (encoding, data) := payload firstChunkNonempty units
    data.length ≤ limit ∧
      bytes.length = match encoding with
        | .direct => data.length
        | .legacy => 7 * data.length / 8 := by
  unfold decode at success
  rcases h : payload firstChunkNonempty units with ⟨encoding, data⟩
  simp only [h] at success ⊢
  split at success
  · contradiction
  · rename_i withinLimit
    refine ⟨by omega, ?_⟩
    cases encoding <;> split at success <;> simp_all
    all_goals rw [← success.2]; simp [unpack7_length, show (0 : Nat) < 8 by decide]

theorem decode_length_le {firstChunkNonempty : Bool} {units : List Nat} {limit : Nat} {bytes : List UInt8}
    (success : decode firstChunkNonempty units limit = some bytes) : bytes.length ≤ limit := by
  have length := decode_length success
  rcases h : payload firstChunkNonempty units with ⟨encoding, data⟩
  simp only [h] at length
  cases encoding <;> simp_all <;> omega

end ParserProofs.KotlinMetadata

set_option warningAsError true

namespace ParserProofs.KotlinMetadataD1Decode

def lowSevenBits (unit : Nat) : Nat := ((unit + 65535) % 65536) % 128

def packLoop (units : List Nat) (buffer bits : Nat) (acc : List UInt8) : List UInt8 :=
  match units with
  | [] => acc.reverse
  | unit :: rest =>
    let nextBuffer := buffer + lowSevenBits unit * 2 ^ bits
    let nextBits := bits + 7
    if nextBits >= 8 then
      packLoop rest (nextBuffer / 256) (nextBits - 8) (UInt8.ofNat (nextBuffer % 256) :: acc)
    else
      packLoop rest nextBuffer nextBits acc

def packLegacy (units : List Nat) : List UInt8 := packLoop units 0 0 []

def decodeUnits : List Nat → List UInt8
  | [] => []
  | marker :: rest =>
    if marker == 0 then
      rest.map fun unit => UInt8.ofNat (unit % 256)
    else if marker == 0xFFFF then
      packLegacy rest
    else
      packLegacy (marker :: rest)

theorem empty_input_decodes_empty : decodeUnits [] = [] := rfl

theorem zero_marker_uses_truncated_units :
    decodeUnits [0, 65, 0x20AC, 0xD83D] = [65, 172, 61] := by native_decide

theorem empty_legacy_payload_decodes_empty :
    decodeUnits [0xFFFF] = [] := by native_decide

theorem all_one_bit_payload_packs_in_order :
    decodeUnits [0xFFFF, 2, 2, 2, 2, 2, 2, 2, 2] = [129, 64, 32, 16, 8, 4, 2] := by native_decide

theorem increasing_bit_patterns_cross_unit_boundary :
    decodeUnits [0xFFFF, 2, 3, 4, 5] = [1, 193, 128] := by native_decide

theorem non_ascii_code_unit_contributes_low_seven_bits :
    decodeUnits [0xFFFF, 0x20AD, 2] = [172] := by native_decide

theorem missing_marker_starts_with_first_unit :
    decodeUnits [2, 2, 2, 2, 2, 2, 2, 2] = [129, 64, 32, 16, 8, 4, 2] := by native_decide

end ParserProofs.KotlinMetadataD1Decode

set_option warningAsError true

namespace ParserProofs.LibraryManifestSchema

inductive Profile where
  | full
  | minimal
  deriving DecidableEq

inductive TextPresence where
  | missing
  | empty
  | nonempty
  deriving DecidableEq

structure Manifest where
  formatVersion : Option UInt64 := none
  moduleName : TextPresence := .missing
  languageVersion : Option String := none
  target : Option String := none
  libraryKind : Option String := none
  stdlibProfile : Option String := none
  stdlibHash : Option String := none
  compilerVersion : TextPresence := .missing

inductive Diagnostic where
  | missingFormatVersion
  | unsupportedFormatVersion
  | missingModuleName
  | emptyModuleName
  | missingLanguageVersion
  | unsupportedLanguageVersion
  | missingLibraryTarget
  | missingStdlibTarget
  | targetMismatch
  | wrongStdlibKind
  | unknownStdlibProfile
  | missingStdlibHash
  | stdlibHashMismatch
  | emptyCompilerVersion
  deriving DecidableEq

def Diagnostic.isError : Diagnostic → Bool
  | .missingLanguageVersion | .missingLibraryTarget | .emptyCompilerVersion => false
  | _ => true

inductive Plan where
  | needsHash (profile : Profile)
  | complete (profile : Profile) (diagnostics : List Diagnostic)
  deriving DecidableEq

def accepted (diagnostics : List Diagnostic) : Bool :=
  diagnostics.all (fun diagnostic => !diagnostic.isError)

def declaredProfile : Option String → Option Profile
  | none | some "" | some "full" => some .full
  | some "minimal" => some .minimal
  | _ => none

def nonempty (value : Option String) : Option String :=
  value.filter (fun text => !text.isEmpty)

def plan (manifest : Manifest) (currentTarget : String) (isStdlib : Bool)
    (bundledHash : Option String) : Plan := Id.run do
  let declared := declaredProfile manifest.stdlibProfile
  let profile := declared.getD .full
  let mut hashIssue := none
  if isStdlib then
    match nonempty manifest.stdlibHash with
    | none => hashIssue := some .missingStdlibHash
    | some hash =>
      match bundledHash with
      | none => return .needsHash profile
      | some expected =>
        if hash != expected then hashIssue := some .stdlibHashMismatch
  let formatIssue := match manifest.formatVersion with
    | none => some .missingFormatVersion
    | some v => if v == 1 || v == 2 then none else some .unsupportedFormatVersion
  let moduleIssue := match manifest.moduleName with
    | .missing => some .missingModuleName
    | .empty => some .emptyModuleName
    | .nonempty => none
  let languageIssue := match manifest.languageVersion with
    | none => some .missingLanguageVersion
    | some v => if v == "2.3.10" || v == "2.4.20" then none else some .unsupportedLanguageVersion
  let targetIssue := match nonempty manifest.target with
    | none => some (if isStdlib then .missingStdlibTarget else .missingLibraryTarget)
    | some target => if target == currentTarget then none else some .targetMismatch
  let kindIssue := if isStdlib && manifest.libraryKind != some "stdlib"
    then some .wrongStdlibKind else none
  let profileIssue := if isStdlib && declared.isNone then some .unknownStdlibProfile else none
  let compilerIssue := if manifest.compilerVersion == .empty then some .emptyCompilerVersion else none
  return .complete profile
    ([formatIssue, moduleIssue, languageIssue, targetIssue, kindIssue, profileIssue, hashIssue,
      compilerIssue].filterMap id)

theorem suppliedHashCompletes (manifest : Manifest) (target hash : String)
    (isStdlib : Bool) (profile : Profile) :
    plan manifest target isStdlib (some hash) ≠ .needsHash profile := by
  cases isStdlib <;> cases h : nonempty manifest.stdlibHash <;> simp [plan, h, Id.run]
  split <;> simp [Id.run]

theorem warningOnlyAccepted :
    accepted [.missingLanguageVersion, .missingLibraryTarget, .emptyCompilerVersion] = true := by
  decide

theorem multipleDiagnosticsInSchemaOrder :
    plan { formatVersion := some 3, moduleName := .empty, languageVersion := some "3",
           target := some "other", libraryKind := some "", stdlibProfile := some "custom",
           stdlibHash := some "old", compilerVersion := .empty } "host" true (some "new") =
      .complete .full [.unsupportedFormatVersion, .emptyModuleName, .unsupportedLanguageVersion,
                       .targetMismatch, .wrongStdlibKind, .unknownStdlibProfile, .stdlibHashMismatch,
                       .emptyCompilerVersion] := by
  decide

end ParserProofs.LibraryManifestSchema

namespace ParserProofs

inductive ScanMode where
  | outside
  | inTypeVar
  | inClass
  deriving DecidableEq, Repr

structure ScanState where
  mode : ScanMode
  depth : Nat
  name : List UInt8
  stack : List (List UInt8)
  refs : List (List UInt8)
  deriving Repr

def semiB : UInt8 := 59
def colonB : UInt8 := 58
def ltB : UInt8 := 60
def dotB : UInt8 := 46
def dollarB : UInt8 := 36
def gtB : UInt8 := 62
def lB : UInt8 := 76
def tB : UInt8 := 84

@[simp] def emit (st : ScanState) (nextMode : ScanMode) : ScanState :=
  match st with
  | ⟨_, depth, name, stack, refs⟩ =>
    if name.isEmpty then ⟨nextMode, depth, [], stack, refs⟩
    else ⟨nextMode, depth, [], stack, name.reverse :: refs⟩

def scanStep (st : ScanState) (c : UInt8) : ScanState :=
  match st with
  | ⟨.outside, depth, name, stack, refs⟩ =>
    if c == lB then ⟨.inClass, depth, [], name :: stack, refs⟩
    else if c == tB then ⟨.inTypeVar, depth, name, stack, refs⟩
    else if c == gtB then
      if depth == 0 then ⟨.outside, depth, name, stack, refs⟩
      else ⟨.inClass, depth - 1, name, stack, refs⟩
    else ⟨.outside, depth, name, stack, refs⟩
  | ⟨.inTypeVar, depth, name, stack, refs⟩ =>
    if c == semiB || c == colonB then ⟨.outside, depth, name, stack, refs⟩ else ⟨.inTypeVar, depth, name, stack, refs⟩
  | ⟨.inClass, depth, name, stack, refs⟩ =>
    if c == semiB then
      let refs' := if name.isEmpty then refs else name.reverse :: refs
      ⟨.outside, depth, stack.getD 0 [], stack.drop 1, refs'⟩
    else if c == ltB then
      let refs' := if name.isEmpty then refs else name.reverse :: refs
      ⟨.outside, depth + 1, name, stack, refs'⟩
    else if c == dotB then ⟨.inClass, depth, dollarB :: name, stack, refs⟩
    else ⟨.inClass, depth, c :: name, stack, refs⟩

def finalizeScan (st : ScanState) : ScanState :=
  if st.mode == .inClass then emit st .outside else st

def scanAll (bytes : List UInt8) : List (List UInt8) :=
  (finalizeScan (bytes.foldl scanStep ⟨.outside, 0, [], [], []⟩)).refs.reverse

def scanStepInv : ScanState → Prop
  | ⟨_, _, name, stack, refs⟩ =>
    (∀ c ∈ name, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB) ∧
    (∀ n ∈ stack, ∀ c ∈ n, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB) ∧
    (∀ r ∈ refs, ∀ c ∈ r, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB)

private def emptyNameInv : ∀ c' ∈ ([] : List UInt8), c' ≠ semiB ∧ c' ≠ ltB ∧ c' ≠ dotB :=
  fun _ hc' => nomatch hc'

theorem scanStep_preserves (st : ScanState) (c : UInt8) (h : scanStepInv st) : scanStepInv (scanStep st c) := by
  cases st with
  | mk mode depth name stack refs =>
    obtain ⟨hn, hs, hr⟩ := h
    unfold scanStep scanStepInv
    cases mode with
    | outside =>
      simp only
      by_cases hl : (c == lB) = true
      · simp only [hl, ite_true]
        refine ⟨emptyNameInv, ?_, hr⟩
        intro n hmem
        simp at hmem
        cases hmem with
        | inl hh =>
          subst hh
          exact hn
        | inr hh => exact hs n hh
      · simp only [hl, ite_false]
        by_cases ht : (c == tB) = true
        · simp only [ht, ite_true]
          exact ⟨hn, hs, hr⟩
        · simp only [ht, ite_false]
          by_cases hg : (c == gtB) = true
          · simp only [hg, ite_true]
            by_cases h0 : (depth == 0) = true
            · simp only [h0, ite_true]
              exact ⟨hn, hs, hr⟩
            · simp only [h0, ite_false]
              exact ⟨hn, hs, hr⟩
          · simp only [hg, ite_false]
            exact ⟨hn, hs, hr⟩
    | inTypeVar =>
      simp only
      by_cases hsb : (c == semiB || c == colonB) = true
      · simp only [hsb, ite_true]
        exact ⟨hn, hs, hr⟩
      · simp only [hsb, ite_false]
        exact ⟨hn, hs, hr⟩
    | inClass =>
      simp only
      by_cases hsb : (c == semiB) = true
      · simp only [hsb, ite_true]
        have hdrop : ∀ n ∈ stack.drop 1, ∀ c' ∈ n, c' ≠ semiB ∧ c' ≠ ltB ∧ c' ≠ dotB := by
          intro n hmem
          exact hs n (List.mem_of_mem_drop hmem)
        have hhead : ∀ c' ∈ stack.getD 0 [], c' ≠ semiB ∧ c' ≠ ltB ∧ c' ≠ dotB := by
          intro c' hc'
          cases stack with
          | nil => nomatch hc'
          | cons top rest =>
            simp [List.getD] at hc'
            exact hs top (by simp) c' hc'
        constructor
        · exact hhead
        constructor
        · exact hdrop
        · by_cases he : name.isEmpty = true
          · simp only [he, ite_true]
            exact hr
          · simp only [he, ite_false]
            intro r hmem
            simp at hmem
            cases hmem with
            | inl hh =>
              subst hh
              intro c' hc'
              exact hn c' (List.mem_reverse.mp hc')
            | inr hh => exact hr r hh
      · simp only [hsb, ite_false]
        by_cases hlt : (c == ltB) = true
        · simp only [hlt, ite_true]
          constructor
          · exact hn
          constructor
          · exact hs
          · by_cases he : name.isEmpty = true
            · simp only [he, ite_true]
              exact hr
            · simp only [he, ite_false]
              intro r hmem
              simp at hmem
              cases hmem with
              | inl hh =>
                subst hh
                intro c' hc'
                exact hn c' (List.mem_reverse.mp hc')
              | inr hh => exact hr r hh
        · simp only [hlt, ite_false]
          by_cases hd : (c == dotB) = true
          · simp only [hd, ite_true]
            refine ⟨?_, hs, hr⟩
            intro c' hc'
            simp at hc'
            cases hc' with
            | inl hh =>
              subst hh
              exact ⟨by decide, by decide, by decide⟩
            | inr hh => exact hn c' hh
          · simp only [hd, ite_false]
            refine ⟨?_, hs, hr⟩
            intro c' hc'
            simp at hc'
            cases hc' with
            | inl hh =>
              subst hh
              exact ⟨by simp_all, by simp_all, by simp_all⟩
            | inr hh => exact hn c' hh

theorem foldl_inv (init : ScanState) (h0 : scanStepInv init) :
    ∀ (bytes : List UInt8), scanStepInv (bytes.foldl scanStep init) := by
  intro bytes
  induction bytes generalizing init with
  | nil => simpa using h0
  | cons b rest ih =>
    simp only [List.foldl]
    exact ih (scanStep init b) (scanStep_preserves init b h0)

theorem emit_inv (st : ScanState) (m : ScanMode) (h : scanStepInv st) : scanStepInv (emit st m) := by
  cases st with
  | mk mode depth name stack refs =>
    obtain ⟨hn, hs, hr⟩ := h
    unfold emit scanStepInv
    simp only
    by_cases he : name.isEmpty = true
    · simp only [he, ite_true]
      exact ⟨emptyNameInv, hs, hr⟩
    · simp only [he, ite_false]
      refine ⟨emptyNameInv, hs, ?_⟩
      intro r hmem
      simp at hmem
      cases hmem with
      | inl hh =>
        subst hh
        intro c' hc'
        exact hn c' (List.mem_reverse.mp hc')
      | inr hh => exact hr r hh

theorem finalizeScan_inv (st : ScanState) (h : scanStepInv st) : scanStepInv (finalizeScan st) := by
  unfold finalizeScan
  split
  · exact emit_inv _ _ h
  · exact h

theorem output_names_have_no_signature_syntax (bytes : List UInt8) :
    ∀ r ∈ scanAll bytes, ∀ c ∈ r, c ≠ semiB ∧ c ≠ ltB ∧ c ≠ dotB := by
  intro r hr c hc
  have hbase : scanStepInv (bytes.foldl scanStep ⟨.outside, 0, [], [], []⟩) :=
    foldl_inv ⟨.outside, 0, [], [], []⟩ ⟨emptyNameInv, (fun _ h' => nomatch h'), (fun _ hr' => nomatch hr')⟩ bytes
  have hf := finalizeScan_inv _ hbase
  exact hf.2.2 r (List.mem_reverse.mp hr) c hc

end ParserProofs

set_option warningAsError true

namespace ParserProofs.ExternalCalleeNames

inductive CalleeKind where
  | ordinary
  | stringLength
  | bitwiseAnd
  | bitwiseOr
  | bitwiseXor
  | doubleRoundToInt
  | floatRoundToInt
  | doubleRoundToLong
  | floatRoundToLong
  | assert
  | assertLazy
deriving Repr, DecidableEq

inductive PrimitiveAlias where
  | none
  | bitwiseAnd
  | bitwiseOr
  | bitwiseXor
  | doubleRoundToInt
  | floatRoundToInt
  | doubleRoundToLong
  | floatRoundToLong
  | preconditionAssert
  | preconditionAssertLazy
deriving Repr, DecidableEq

def isBitwisePrimitive : CalleeKind → Bool
  | .bitwiseAnd | .bitwiseOr | .bitwiseXor => true
  | _ => false

def unconditionalPrimitiveAlias : CalleeKind → PrimitiveAlias
  | .bitwiseAnd => .bitwiseAnd
  | .bitwiseOr => .bitwiseOr
  | .bitwiseXor => .bitwiseXor
  | .doubleRoundToInt => .doubleRoundToInt
  | .floatRoundToInt => .floatRoundToInt
  | .doubleRoundToLong => .doubleRoundToLong
  | .floatRoundToLong => .floatRoundToLong
  | .assert => .preconditionAssert
  | .assertLazy => .preconditionAssertLazy
  | _ => .none

def primitiveAlias (kind : CalleeKind) (hasValidResolvedSymbol : Bool) : PrimitiveAlias :=
  if isBitwisePrimitive kind && hasValidResolvedSymbol then
    .none
  else
    unconditionalPrimitiveAlias kind

theorem resolved_bitwise_primitive_has_no_alias (kind : CalleeKind)
    (bitwise : isBitwisePrimitive kind = true) :
    primitiveAlias kind true = .none := by
  simp [primitiveAlias, bitwise]

theorem unresolved_primitive_uses_alias_table (kind : CalleeKind) :
    primitiveAlias kind false = unconditionalPrimitiveAlias kind := by
  simp [primitiveAlias]

theorem nonbitwise_alias_is_independent_of_resolution (kind : CalleeKind)
    (notBitwise : isBitwisePrimitive kind = false) (resolved : Bool) :
    primitiveAlias kind resolved = unconditionalPrimitiveAlias kind := by
  simp [primitiveAlias, notBitwise]

theorem ordinary_callee_has_no_primitive_alias (resolved : Bool) :
    primitiveAlias .ordinary resolved = .none := by
  cases resolved <;> rfl

theorem string_length_has_no_primitive_alias (resolved : Bool) :
    primitiveAlias .stringLength resolved = .none := by
  cases resolved <;> rfl

def effectiveEntryKey (rawKey canonicalStringLengthKey : Nat)
    (kind : CalleeKind) (argumentCount : Nat) : Nat :=
  if kind = .stringLength ∧ argumentCount = 1 then
    canonicalStringLengthKey
  else
    rawKey

theorem string_length_unary_uses_canonical_entry (rawKey canonicalStringLengthKey : Nat) :
    effectiveEntryKey rawKey canonicalStringLengthKey .stringLength 1 = canonicalStringLengthKey := by
  simp [effectiveEntryKey]

theorem string_length_nonunary_keeps_raw_entry (rawKey canonicalStringLengthKey argumentCount : Nat)
    (nonunary : argumentCount ≠ 1) :
    effectiveEntryKey rawKey canonicalStringLengthKey .stringLength argumentCount = rawKey := by
  simp [effectiveEntryKey, nonunary]

theorem ordinary_entry_keeps_raw_key (rawKey canonicalStringLengthKey argumentCount : Nat) :
    effectiveEntryKey rawKey canonicalStringLengthKey .ordinary argumentCount = rawKey := by
  simp [effectiveEntryKey]

def recordArgumentCount (counts : Std.HashMap Nat Nat) (rawKey canonicalStringLengthKey : Nat)
    (kind : CalleeKind) (argumentCount : Nat) : Std.HashMap Nat Nat :=
  let key := effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount
  counts.insert key (max (counts.getD key 0) argumentCount)

theorem record_argument_count_keeps_maximum (counts : Std.HashMap Nat Nat)
    (rawKey canonicalStringLengthKey : Nat) (kind : CalleeKind) (argumentCount : Nat) :
    let key := effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount
    (recordArgumentCount counts rawKey canonicalStringLengthKey kind argumentCount)[key]? =
      some (max (counts.getD key 0) argumentCount) := by
  simp [recordArgumentCount]

theorem record_argument_count_preserves_other_keys (counts : Std.HashMap Nat Nat)
    (rawKey canonicalStringLengthKey other : Nat) (kind : CalleeKind) (argumentCount : Nat)
    (distinct : effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount ≠ other) :
    (recordArgumentCount counts rawKey canonicalStringLengthKey kind argumentCount)[other]? =
      counts[other]? := by
  simp [recordArgumentCount, Std.HashMap.getElem?_insert, distinct]

theorem primitive_entry_keeps_raw_key (kind : CalleeKind)
    (primitive : unconditionalPrimitiveAlias kind ≠ .none)
    (rawKey canonicalStringLengthKey argumentCount : Nat) :
    effectiveEntryKey rawKey canonicalStringLengthKey kind argumentCount = rawKey := by
  cases kind <;> simp [unconditionalPrimitiveAlias] at primitive <;> simp [effectiveEntryKey]

def encodeCalleeKind : CalleeKind → UInt64
  | .ordinary => 0
  | .stringLength => 1
  | .bitwiseAnd => 2
  | .bitwiseOr => 3
  | .bitwiseXor => 4
  | .doubleRoundToInt => 5
  | .floatRoundToInt => 6
  | .doubleRoundToLong => 7
  | .floatRoundToLong => 8
  | .assert => 9
  | .assertLazy => 10

def decodeCalleeKind : UInt64 → CalleeKind
  | 1 => .stringLength
  | 2 => .bitwiseAnd
  | 3 => .bitwiseOr
  | 4 => .bitwiseXor
  | 5 => .doubleRoundToInt
  | 6 => .floatRoundToInt
  | 7 => .doubleRoundToLong
  | 8 => .floatRoundToLong
  | 9 => .assert
  | 10 => .assertLazy
  | _ => .ordinary

def encodePrimitiveAlias : PrimitiveAlias → UInt64
  | .none => 0
  | .bitwiseAnd => 1
  | .bitwiseOr => 2
  | .bitwiseXor => 3
  | .doubleRoundToInt => 4
  | .floatRoundToInt => 5
  | .doubleRoundToLong => 6
  | .floatRoundToLong => 7
  | .preconditionAssert => 8
  | .preconditionAssertLazy => 9

theorem decode_encode_callee_kind (kind : CalleeKind) :
    decodeCalleeKind (encodeCalleeKind kind) = kind := by
  cases kind <;> rfl

end ParserProofs.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.ExternalPhysicalSignature

inductive ABIKind where
  | other
  | handle
  | intptr
  deriving BEq, DecidableEq, Repr

inductive TypeResolution where
  | original
  | any
  | int
  deriving BEq, DecidableEq, Repr

inductive PhysicalKind where
  | word
  | stringAggregate
  | outPointer
  deriving BEq, DecidableEq, Repr

structure ParameterInput where
  logicalStringAggregate : Bool
  isVararg : Bool
  abiKind : ABIKind
  deriving BEq, DecidableEq, Repr

structure SignatureInput where
  parameters : List ParameterInput
  hasRuntimeSpec : Bool
  abiParameterCountMatches : Bool
  isRawNumericComparisonHelper : Bool
  appendThrownChannel : Bool
  returnConversionLogicalStringAggregate : Bool
  returnFallbackLogicalStringAggregate : Bool
  returnABIKind : ABIKind
  deriving BEq, DecidableEq, Repr

def isHandle : ABIKind → Bool
  | .handle => true
  | .intptr => true
  | _ => false

def isIntptr : ABIKind → Bool
  | .intptr => true
  | _ => false

def resolveParameter (input : SignatureInput) (parameter : ParameterInput) : TypeResolution :=
  if parameter.isVararg then
    .any
  else if input.abiParameterCountMatches && input.isRawNumericComparisonHelper && isIntptr parameter.abiKind then
    .int
  else if input.abiParameterCountMatches && parameter.logicalStringAggregate && isHandle parameter.abiKind then
    .int
  else
    .original

def resolveReturn (input : SignatureInput) : TypeResolution :=
  if input.hasRuntimeSpec && input.isRawNumericComparisonHelper && isIntptr input.returnABIKind then
    .int
  else if input.hasRuntimeSpec && input.returnConversionLogicalStringAggregate && isHandle input.returnABIKind then
    .int
  else
    .original

def physicalKind (resolution : TypeResolution) (logicalStringAggregate : Bool) : PhysicalKind :=
  match resolution with
  | .original => if logicalStringAggregate then .stringAggregate else .word
  | .any | .int => .word

def physicalParameter (input : SignatureInput) (parameter : ParameterInput) : PhysicalKind :=
  physicalKind (resolveParameter input parameter) parameter.logicalStringAggregate

def logicalPhysicalParameters (input : SignatureInput) : List PhysicalKind :=
  input.parameters.map (physicalParameter input)

def physicalParameters (input : SignatureInput) : List PhysicalKind :=
  logicalPhysicalParameters input ++ (if input.appendThrownChannel then [.outPointer] else [])

def physicalReturn (input : SignatureInput) : PhysicalKind :=
  physicalKind (resolveReturn input) input.returnFallbackLogicalStringAggregate

theorem physical_parameter_count (input : SignatureInput) :
    (physicalParameters input).length = input.parameters.length + (if input.appendThrownChannel then 1 else 0) := by
  cases h : input.appendThrownChannel <;>
    simp [physicalParameters, logicalPhysicalParameters, h]

theorem without_thrown_channel_parameters_are_exactly_logical_order (input : SignatureInput)
    (h : input.appendThrownChannel = false) :
    physicalParameters input = logicalPhysicalParameters input := by
  simp [physicalParameters, h]

theorem thrown_channel_is_out_pointer_suffix (input : SignatureInput)
    (h : input.appendThrownChannel = true) :
    physicalParameters input = logicalPhysicalParameters input ++ [.outPointer] := by
  simp [physicalParameters, h]

theorem vararg_parameter_resolves_to_any (input : SignatureInput) (parameter : ParameterInput)
    (h : parameter.isVararg = true) :
    resolveParameter input parameter = .any := by
  simp [resolveParameter, h]

theorem raw_numeric_intptr_parameter_resolves_to_int (input : SignatureInput) (parameter : ParameterInput)
    (hnotvararg : parameter.isVararg = false)
    (hmatch : input.abiParameterCountMatches = true)
    (hraw : input.isRawNumericComparisonHelper = true)
    (hk : parameter.abiKind = .intptr) :
    resolveParameter input parameter = .int := by
  simp [resolveParameter, hnotvararg, hmatch, hraw, hk, isIntptr]

theorem string_handle_parameter_resolves_to_int (input : SignatureInput) (parameter : ParameterInput)
    (hnotvararg : parameter.isVararg = false)
    (hmatch : input.abiParameterCountMatches = true)
    (hstring : parameter.logicalStringAggregate = true)
    (hk : parameter.abiKind = .handle) :
    resolveParameter input parameter = .int := by
  cases input.isRawNumericComparisonHelper <;>
    simp [resolveParameter, hnotvararg, hmatch, hstring, hk, isHandle, isIntptr]

theorem unmodified_string_aggregate_is_structural (resolution : TypeResolution)
    (h : resolution = .original) :
    physicalKind resolution true = .stringAggregate := by
  simp [physicalKind, h]

theorem rewritten_parameter_is_word (resolution : TypeResolution) (logicalStringAggregate : Bool)
    (h : resolution ≠ .original) :
    physicalKind resolution logicalStringAggregate = .word := by
  cases resolution <;> simp at h <;> simp [physicalKind]

theorem raw_numeric_intptr_return_resolves_to_int (input : SignatureInput)
    (hspec : input.hasRuntimeSpec = true)
    (hraw : input.isRawNumericComparisonHelper = true)
    (hk : input.returnABIKind = .intptr) :
    resolveReturn input = .int := by
  simp [resolveReturn, hspec, hraw, hk, isIntptr]

theorem string_handle_return_resolves_to_int (input : SignatureInput)
    (hspec : input.hasRuntimeSpec = true)
    (hstring : input.returnConversionLogicalStringAggregate = true)
    (hk : input.returnABIKind = .handle) :
    resolveReturn input = .int := by
  cases input.isRawNumericComparisonHelper <;> simp [resolveReturn, hspec, hstring, hk, isHandle, isIntptr]

end ParserProofs.ExternalPhysicalSignature
