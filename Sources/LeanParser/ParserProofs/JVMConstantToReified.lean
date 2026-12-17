import Std

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.JVMConstantPoolScan

inductive Shape where
  | utf8
  | fixed (payloadBytes : Nat) (wide : Bool)
  deriving DecidableEq

def shape (tag : UInt8) : Option Shape :=
  match tag with
  | 1 => some .utf8
  | 3 | 4 | 9 | 10 | 11 | 12 | 17 | 18 => some (.fixed 4 false)
  | 5 | 6 => some (.fixed 8 true)
  | 7 | 8 | 16 | 19 | 20 => some (.fixed 2 false)
  | 15 => some (.fixed 3 false)
  | _ => none

private def jvmsShapes : List (UInt8 × Shape) :=
  [(1, .utf8), (3, .fixed 4 false), (4, .fixed 4 false), (5, .fixed 8 true),
   (6, .fixed 8 true), (7, .fixed 2 false), (8, .fixed 2 false), (9, .fixed 4 false),
   (10, .fixed 4 false), (11, .fixed 4 false), (12, .fixed 4 false), (15, .fixed 3 false),
   (16, .fixed 2 false), (17, .fixed 4 false), (18, .fixed 4 false), (19, .fixed 2 false),
   (20, .fixed 2 false)]

set_option maxRecDepth 4096 in
theorem shape_matches_jvms (tag : UInt8) :
    shape tag = (jvmsShapes.lookup tag) := by
  have allTags : ∀ i : Fin 256, shape i.val.toUInt8 = jvmsShapes.lookup i.val.toUInt8 := by
    decide
  simpa using allTags tag.toFin

def readU2 (bytes : ByteArray) (offset : Nat) : Option Nat := do
  let high ← bytes[offset]?
  let low ← bytes[offset + 1]?
  return high.toNat * 256 + low.toNat

def readLayout (bytes : ByteArray) (offset : Nat) : Option (Nat × Bool) := do
  let tag ← bytes[offset]?
  match ← shape tag with
  | .utf8 =>
    let length ← readU2 bytes (offset + 1)
    return (3 + length, false)
  | .fixed payloadBytes wide => return (1 + payloadBytes, wide)

def slotWidth (wide : Bool) : Nat := if wide then 2 else 1

def appendEntry (sizes : Array Nat) (length : Nat) (wide : Bool) : Array Nat :=
  let sizes := sizes.push length
  if wide then sizes.push 0 else sizes

def scanEntries (bytes : ByteArray) (offset remaining : Nat) (sizes : Array Nat) :
    Option (Nat × Array Nat) :=
  if remaining = 0 then
    some (offset, sizes)
  else
    match readLayout bytes offset with
    | none => none
    | some (length, wide) =>
      let next := offset + length
      if next ≤ bytes.size ∧ slotWidth wide ≤ remaining then
        scanEntries bytes next (remaining - slotWidth wide) (appendEntry sizes length wide)
      else none
termination_by remaining
decreasing_by
  have : 0 < slotWidth wide := by cases wide <;> decide
  omega

def scan (bytes : ByteArray) (start : Nat) : Option (Nat × Array Nat) := do
  let count ← readU2 bytes start
  if count = 0 then none
  else scanEntries bytes (start + 2) (count - 1) #[]

theorem invalid_tag_rejected (bytes : ByteArray) (offset : Nat) (tag : UInt8)
    (atTag : bytes[offset]? = some tag) (invalid : jvmsShapes.lookup tag = none) :
    readLayout bytes offset = none := by
  simp [readLayout, atTag, shape_matches_jvms, invalid]

theorem utf8_layout (bytes : ByteArray) (offset : Nat)
    (atTag : bytes[offset]? = some 1) :
    readLayout bytes offset = (readU2 bytes (offset + 1)).map (fun n => (3 + n, false)) := by
  cases h : readU2 bytes (offset + 1) <;> simp [readLayout, atTag, shape, h]

theorem fixed_layout (bytes : ByteArray) (offset : Nat) (tag : UInt8) (size : Nat) (wide : Bool)
    (atTag : bytes[offset]? = some tag) (spec : jvmsShapes.lookup tag = some (.fixed size wide)) :
    readLayout bytes offset = some (1 + size, wide) := by
  simp [readLayout, atTag, shape_matches_jvms, spec]

theorem wide_slot_step (index count : Nat) (sizes : Array Nat) (length : Nat)
    (room : slotWidth true ≤ count - index) :
    index + 1 < count ∧ index + slotWidth true = index + 2 ∧
      (appendEntry sizes length true)[sizes.size + 1]? = some 0 := by
  simp [slotWidth] at room
  constructor
  · omega
  · refine ⟨rfl, ?_⟩
    change ((sizes.push length).push 0)[sizes.size + 1]? = some 0
    rw [Array.getElem?_push]
    simp

theorem scanEntries_bounds (bytes : ByteArray) (offset remaining : Nat) (sizes : Array Nat)
    (result : Nat × Array Nat) (startBound : offset ≤ bytes.size)
    (ok : scanEntries bytes offset remaining sizes = some result) :
    offset ≤ result.1 ∧ result.1 ≤ bytes.size ∧ result.2.size = sizes.size + remaining := by
  induction remaining using Nat.strongRecOn generalizing offset sizes with
  | ind remaining ih =>
    rw [scanEntries] at ok
    split at ok
    · rename_i empty
      cases ok
      simp [empty, startBound]
    · split at ok
      · contradiction
      · rename_i length wide layout
        dsimp at ok
        split at ok
        · rename_i fits
          have positive : 0 < slotWidth wide := by cases wide <;> decide
          have smaller : remaining - slotWidth wide < remaining := by omega
          obtain ⟨lower, upper, size⟩ := ih _ smaller _ _ fits.1 ok
          have pushed : (appendEntry sizes length wide).size = sizes.size + slotWidth wide := by
            cases wide <;> simp [appendEntry, slotWidth]
          rw [pushed] at size
          exact ⟨by omega, upper, by have := fits.2; omega⟩
        · contradiction

theorem readU2_bounds (bytes : ByteArray) (offset value : Nat)
    (ok : readU2 bytes offset = some value) :
    offset + 2 ≤ bytes.size ∧ value < 65536 := by
  cases highAt : bytes[offset]? with
  | none => simp [readU2, highAt] at ok
  | some high =>
    cases lowAt : bytes[offset + 1]? with
    | none => simp [readU2, highAt, lowAt] at ok
    | some low =>
      have inBounds : offset + 1 < bytes.size := by
        by_cases h : offset + 1 < bytes.size
        · exact h
        · rw [getElem?_neg bytes (offset + 1) h] at lowAt
          contradiction
      simp [readU2, highAt, lowAt] at ok
      have highBound := high.toNat_lt
      have lowBound := low.toNat_lt
      omega

theorem scan_bounds (bytes : ByteArray) (start : Nat) (result : Nat × Array Nat)
    (ok : scan bytes start = some result) :
    ∃ count, readU2 bytes start = some count ∧ 0 < count ∧ count < 65536 ∧
      result.2.size + 1 = count ∧ start + 2 ≤ result.1 ∧ result.1 ≤ bytes.size := by
  cases header : readU2 bytes start with
  | none => simp [scan, header] at ok
  | some count =>
    simp only [scan, header] at ok
    change (if count = 0 then none else scanEntries bytes (start + 2) (count - 1) #[]) = some result at ok
    split at ok
    · contradiction
    · obtain ⟨headerEnd, countBound⟩ := readU2_bounds bytes start count header
      obtain ⟨lower, upper, slots⟩ := scanEntries_bounds bytes (start + 2)
        (count - 1) #[] result headerEnd ok
      simp at slots
      exact ⟨count, rfl, by omega, countBound, by omega, lower, upper⟩

theorem truncated_entry_rejected (bytes : ByteArray) (offset remaining length : Nat)
    (sizes : Array Nat) (wide : Bool) (nonempty : remaining ≠ 0)
    (layout : readLayout bytes offset = some (length, wide)) (truncated : bytes.size < offset + length) :
    scanEntries bytes offset remaining sizes = none := by
  have pastEnd : ¬offset + length ≤ bytes.size := by omega
  rw [scanEntries]
  simp [nonempty, layout, pastEnd]

end ParserProofs.JVMConstantPoolScan
end

section
namespace ParserProofs.JVMJarRecords

structure Entry where
  crc : UInt32
  size : UInt32
  nameLength : UInt16
  deriving DecidableEq

def localHeaderSize : Nat := 30
def centralHeaderSize : Nat := 46
def endRecordSize : Nat := 22

def Entry.localSize (entry : Entry) : Nat :=
  localHeaderSize + entry.nameLength.toNat + entry.size.toNat

def Entry.centralSize (entry : Entry) : Nat :=
  centralHeaderSize + entry.nameLength.toNat

def le : Nat → Nat → List UInt8
  | 0, _ => []
  | width + 1, value => UInt8.ofNat (value % 256) :: le width (value / 256)

def storedFields (entry : Entry) : List UInt8 :=
  le 2 20 ++ le 2 0x0800 ++ le 2 0 ++ le 2 0 ++ le 2 0x0021 ++
  le 4 entry.crc.toNat ++ le 4 entry.size.toNat ++ le 4 entry.size.toNat ++
  le 2 entry.nameLength.toNat ++ le 2 0

def localHeader (entry : Entry) : List UInt8 :=
  le 4 0x04034b50 ++ storedFields entry

def centralHeader (entry : Entry) (offset : Nat) : List UInt8 :=
  le 4 0x02014b50 ++ le 2 20 ++ storedFields entry ++
  le 2 0 ++ le 2 0 ++ le 2 0 ++ le 4 0 ++ le 4 offset

def endRecord (count directorySize directoryOffset : Nat) : List UInt8 :=
  le 4 0x06054b50 ++ le 2 0 ++ le 2 0 ++ le 2 count ++ le 2 count ++
  le 4 directorySize ++ le 4 directoryOffset ++ le 2 0

structure Layout where
  placements : List (Entry × Nat)
  directoryOffset : Nat
  directorySize : Nat

def layoutFrom (offset directorySize : Nat) (placed : List (Entry × Nat)) :
    List Entry → Layout
  | [] => ⟨placed.reverse, offset, directorySize⟩
  | entry :: rest =>
    layoutFrom (offset + entry.localSize) (directorySize + entry.centralSize)
      ((entry, offset) :: placed) rest

def plan (entries : List Entry) : Option Layout :=
  let layout := layoutFrom 0 0 [] entries
  if entries.length ≤ 0xffff && layout.directoryOffset ≤ 0xffffffff &&
      layout.directorySize ≤ 0xffffffff then some layout else none

def offsetsFrom (offset : Nat) : List Entry → List (Entry × Nat)
  | [] => []
  | entry :: rest => (entry, offset) :: offsetsFrom (offset + entry.localSize) rest

theorem layoutFrom_placements (entries : List Entry) (offset directorySize : Nat)
    (placed : List (Entry × Nat)) :
    (layoutFrom offset directorySize placed entries).placements =
      placed.reverse ++ offsetsFrom offset entries := by
  induction entries generalizing offset directorySize placed with
  | nil => simp [layoutFrom, offsetsFrom]
  | cons entry rest ih => simp [layoutFrom, offsetsFrom, ih, List.append_assoc]

theorem offsetsFrom_order (entries : List Entry) (offset : Nat) :
    (offsetsFrom offset entries).map Prod.fst = entries := by
  induction entries generalizing offset with
  | nil => rfl
  | cons entry rest ih => simp [offsetsFrom, ih]

theorem layoutFrom_totals (entries : List Entry) (offset directorySize : Nat)
    (placed : List (Entry × Nat)) :
    (layoutFrom offset directorySize placed entries).directoryOffset =
      offset + (entries.map Entry.localSize).sum ∧
    (layoutFrom offset directorySize placed entries).directorySize =
      directorySize + (entries.map Entry.centralSize).sum := by
  induction entries generalizing offset directorySize placed with
  | nil => simp [layoutFrom]
  | cons entry rest ih =>
    simpa [layoutFrom, Nat.add_assoc] using
      ih (offset + entry.localSize) (directorySize + entry.centralSize) ((entry, offset) :: placed)

@[simp] theorem le_length (width value : Nat) : (le width value).length = width := by
  induction width generalizing value with
  | zero => rfl
  | succ width ih => simp [le, ih]

def readLE : List UInt8 → Nat
  | [] => 0
  | byte :: rest => byte.toNat + 256 * readLE rest

theorem readLE_le (width value : Nat) (fits : value < 256 ^ width) :
    readLE (le width value) = value := by
  induction width generalizing value with
  | zero =>
    have : value = 0 := by simpa using fits
    simp [le, readLE, this]
  | succ width ih =>
    have quotient : value / 256 < 256 ^ width := by
      exact (Nat.div_lt_iff_lt_mul (by decide)).2 (by simpa [Nat.pow_succ] using fits)
    simp only [le, readLE, UInt8.toNat_ofNat', Nat.reducePow, Nat.mod_mod, ih _ quotient]
    exact Nat.mod_add_div value 256

theorem record_lengths (entry : Entry) (offset count size : Nat) :
    (localHeader entry).length = localHeaderSize ∧
    (centralHeader entry offset).length = centralHeaderSize ∧
    (endRecord count size offset).length = endRecordSize := by
  simp [localHeader, centralHeader, storedFields, endRecord,
    localHeaderSize, centralHeaderSize, endRecordSize]

theorem local_fields (entry : Entry) :
    (localHeader entry).take 14 = [0x50, 0x4b, 3, 4, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0] ∧
    readLE ((localHeader entry).drop 14 |>.take 4) = entry.crc.toNat ∧
    readLE ((localHeader entry).drop 18 |>.take 4) = entry.size.toNat ∧
    readLE ((localHeader entry).drop 22 |>.take 4) = entry.size.toNat ∧
    readLE ((localHeader entry).drop 26 |>.take 2) = entry.nameLength.toNat := by
  have crcFits : entry.crc.toNat < 256 ^ 4 := entry.crc.toBitVec.isLt
  have sizeFits : entry.size.toNat < 256 ^ 4 := entry.size.toBitVec.isLt
  have nameFits : entry.nameLength.toNat < 256 ^ 2 := entry.nameLength.toBitVec.isLt
  simp [localHeader, storedFields, List.drop_append, List.take_append,
    List.drop_of_length_le, List.take_of_length_le,
    readLE_le _ _ crcFits, readLE_le _ _ sizeFits, readLE_le _ _ nameFits] <;> decide

theorem central_fields (entry : Entry) (offset : Nat) (fits : offset < 256 ^ 4) :
    (centralHeader entry offset).take 16 =
      [0x50, 0x4b, 1, 2, 20, 0, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0] ∧
    ((centralHeader entry offset).drop 16 |>.take 16) =
      ((localHeader entry).drop 14 |>.take 16) ∧
    readLE ((centralHeader entry offset).drop 42 |>.take 4) = offset := by
  simp [localHeader, centralHeader, storedFields, List.drop_append, List.take_append,
    List.drop_of_length_le, List.take_of_length_le,
    readLE_le _ _ fits] <;> decide

theorem end_fields (count size offset : Nat)
    (countFits : count < 256 ^ 2) (sizeFits : size < 256 ^ 4) (offsetFits : offset < 256 ^ 4) :
    (endRecord count size offset).take 8 = [0x50, 0x4b, 5, 6, 0, 0, 0, 0] ∧
    readLE ((endRecord count size offset).drop 8 |>.take 2) = count ∧
    readLE ((endRecord count size offset).drop 10 |>.take 2) = count ∧
    readLE ((endRecord count size offset).drop 12 |>.take 4) = size ∧
    readLE ((endRecord count size offset).drop 16 |>.take 4) = offset ∧
    (endRecord count size offset).drop 20 = [0, 0] := by
  simp [endRecord, List.drop_append, List.take_append,
    List.drop_of_length_le, List.take_of_length_le, readLE_le _ _ countFits,
    readLE_le _ _ sizeFits, readLE_le _ _ offsetFits] <;> decide

end ParserProofs.JVMJarRecords
end

section
namespace ParserProofs.JVMRawConstantPool

def utf8DataOffset : UInt8 := 3

def tag (header : UInt64) : UInt8 :=
  (header >>> 32).toUInt8

def u2 (high low : UInt8) : UInt16 :=
  high.toUInt16 * 256 + low.toUInt16

def firstIndex (header : UInt64) : Nat :=
  (u2 (header >>> 24).toUInt8 (header >>> 16).toUInt8).toNat

def secondIndex (header : UInt64) : Nat :=
  (u2 (header >>> 8).toUInt8 header.toUInt8).toNat

def entry (pool : Array UInt64) (index : Nat) : Option UInt64 :=
  if index = 0 then none else pool[index]?

def taggedEntry (pool : Array UInt64) (index : Nat) (expectedTag : UInt8) : Option UInt64 := do
  let header ← entry pool index
  if tag header = expectedTag then some header else none

def utf8 (pool : Array UInt64) (index : Nat) : Option Nat :=
  (taggedEntry pool index 1).map fun _ => index

def indirectUTF8 (pool : Array UInt64) (index : Nat) (expectedTag : UInt8) : Option Nat := do
  let header ← taggedEntry pool index expectedTag
  utf8 pool (firstIndex header)

def memberTag (value : UInt8) : Bool :=
  value == 9 || value == 10 || value == 11

structure Member where
  owner : Nat
  name : Nat
  descriptor : Nat
  deriving DecidableEq

def member (pool : Array UInt64) (index : Nat) : Option Member := do
  let reference ← entry pool index
  if !memberTag (tag reference) then none else
    let owner ← indirectUTF8 pool (firstIndex reference) 7
    let nameAndType ← taggedEntry pool (secondIndex reference) 12
    let name ← utf8 pool (firstIndex nameAndType)
    let descriptor ← utf8 pool (secondIndex nameAndType)
    some ⟨owner, name, descriptor⟩

theorem u2_big_endian (high low : UInt8) :
    (u2 high low).toNat = high.toNat * 256 + low.toNat := by
  simp [u2, UInt16.toNat_add, UInt16.toNat_mul, UInt8.toNat_toUInt16]
  have := high.toNat_lt
  have := low.toNat_lt
  omega

theorem taggedEntry_eq_some (pool : Array UInt64) (index : Nat) (expectedTag : UInt8) (header : UInt64) :
    taggedEntry pool index expectedTag = some header ↔
      index ≠ 0 ∧ pool[index]? = some header ∧ tag header = expectedTag := by
  by_cases zero : index = 0
  · simp [taggedEntry, entry, zero]
  cases h : pool[index]? with
  | none => simp [taggedEntry, entry, zero, h]
  | some actual =>
    by_cases sameTag : tag actual = expectedTag
    · simp [taggedEntry, entry, zero, h, sameTag]
      intro equal
      simpa [← equal] using sameTag
    · simp [taggedEntry, entry, zero, h, sameTag]
      intro equal
      simpa [← equal] using sameTag

theorem utf8_eq_some (pool : Array UInt64) (index result : Nat) :
    utf8 pool index = some result ↔
      ∃ header, index ≠ 0 ∧ pool[index]? = some header ∧ tag header = 1 ∧ index = result := by
  simp [utf8, taggedEntry_eq_some, and_assoc]

theorem indirectUTF8_eq_some (pool : Array UInt64) (index result : Nat) (expectedTag : UInt8) :
    indirectUTF8 pool index expectedTag = some result ↔
      ∃ header, taggedEntry pool index expectedTag = some header ∧
        utf8 pool (firstIndex header) = some result := by
  exact Option.bind_eq_some_iff

theorem member_eq_some (pool : Array UInt64) (index : Nat) (result : Member) :
    member pool index = some result ↔
      ∃ reference nameAndType, entry pool index = some reference ∧ memberTag (tag reference) = true ∧
        indirectUTF8 pool (firstIndex reference) 7 = some result.owner ∧
        taggedEntry pool (secondIndex reference) 12 = some nameAndType ∧
        utf8 pool (firstIndex nameAndType) = some result.name ∧
        utf8 pool (secondIndex nameAndType) = some result.descriptor := by
  unfold member
  rw [show (entry pool index >>= _) = (entry pool index).bind _ from rfl, Option.bind_eq_some_iff]
  refine exists_congr fun reference => ?_
  by_cases accepted : memberTag (tag reference) = true
  · cases result
    simp [accepted, Option.bind_eq_some_iff, and_left_comm]
  · simp [Bool.eq_false_iff.mpr accepted]

end ParserProofs.JVMRawConstantPool
end

section
namespace ParserProofs.JVMReifiedBody

private def byte (code : Array UInt64) (pc : Nat) : Option Nat := do
  let value ← code[pc]?
  if value ≤ 255 then some value.toNat else none

def u2 (code : Array UInt64) (pc : Nat) : Option Nat := do
  let high ← byte code pc
  let low ← byte code (pc + 1)
  pure (high * 256 + low)

private def signed (value limit : Nat) : Int :=
  if value < limit / 2 then value else (value : Int) - limit

private def i4 (code : Array UInt64) (pc : Nat) : Option Int := do
  let high ← u2 code pc
  let low ← u2 code (pc + 2)
  pure (signed (high * 65536 + low) 4294967296)

private def between (op first last : Nat) : Bool :=
  first ≤ op && op ≤ last

private def width (code : Array UInt64) (pc op : Nat) : Option Nat := do
  if op == 0xaa || op == 0xab then
    let base := ((pc + 4) / 4) * 4
    if op == 0xaa then
      let low ← i4 code (base + 4)
      let high ← i4 code (base + 8)
      if high < low then none else pure (base + 12 + (high - low + 1).toNat * 4 - pc)
    else
      let pairs ← i4 code (base + 4)
      if pairs < 0 then none else pure (base + 8 + pairs.toNat * 8 - pc)
  else if op == 0xc4 then
    pure (if (← byte code (pc + 1)) == 0x84 then 6 else 4)
  else if between op 0 0x0f || between op 0x1a 0x35 || between op 0x3b 0x83 ||
      between op 0x85 0x98 || between op 0xac 0xb1 || [0xbe, 0xbf, 0xc2, 0xc3].contains op then
    pure 1
  else if between op 0x15 0x19 || between op 0x36 0x3a || [0x10, 0x12, 0xa9, 0xbc].contains op then
    pure 2
  else if between op 0x99 0xa8 || between op 0xb2 0xb8 ||
      [0x11, 0x13, 0x14, 0x84, 0xbb, 0xbd, 0xc0, 0xc1, 0xc6, 0xc7].contains op then
    pure 3
  else if op == 0xc5 then pure 4
  else if [0xb9, 0xba, 0xc8, 0xc9].contains op then pure 5
  else none

structure Instruction where
  pc : Nat
  endPC : Nat
  opcode : Nat
  deriving Repr, DecidableEq

def instructionWithLimit (code : Array UInt64) (pc limit : Nat) : Option Instruction := do
  let opcode ← byte code pc
  let length ← width code pc opcode
  if 0 < length ∧ pc + length ≤ limit then some ⟨pc, pc + length, opcode⟩ else none

def instruction (code : Array UInt64) (pc : Nat) : Option Instruction :=
  instructionWithLimit code pc code.size

private def instructionsFrom (code : Array UInt64) (pc : Nat)
    (decoded : Array Instruction) : Nat → Option (Array Instruction)
  | 0 => if pc == code.size then some decoded else none
  | fuel + 1 =>
    if pc == code.size then some decoded else do
      let next ← instruction code pc
      instructionsFrom code next.endPC (decoded.push next) fuel

def instructions (code : Array UInt64) : Option (Array Instruction) :=
  instructionsFrom code 0 #[] code.size

-- The pool word stores the tag above a 32-bit payload. References occupy u2
-- fields in classfile order. UTF8 payloads classify just the three marker spellings.
def poolEntry (pool : Array UInt64) (index tag : Nat) : Option Nat := do
  let entry ← pool[index]?
  if entry.toNat / 4294967296 == tag then some (entry.toNat % 4294967296) else none

def stringIndex (pool : Array UInt64) (index : Nat) : Option Nat := do
  let utf8 ← poolEntry pool index 8
  let _ ← poolEntry pool utf8 1
  pure utf8

inductive Marker where
  | operation
  | classReification
  deriving Repr, DecidableEq

private def memberPayload (pool : Array UInt64) (index : Nat) : Option Nat := do
  let word ← pool[index]?
  if [9, 10, 11].contains (word.toNat / 4294967296) then
    some (word.toNat % 4294967296)
  else none

structure Member where
  owner : Nat
  name : Nat
  descriptor : Nat
  deriving DecidableEq

def member (pool : Array UInt64) (index : Nat) : Option Member := do
  let ref ← memberPayload pool index
  let ownerName ← poolEntry pool (ref / 65536) 7
  let owner ← poolEntry pool ownerName 1
  let nameAndType ← poolEntry pool (ref % 65536) 12
  let name ← poolEntry pool (nameAndType / 65536) 1
  let descriptor ← poolEntry pool (nameAndType % 65536) 1
  pure ⟨owner, name, descriptor⟩

def marker (pool : Array UInt64) (index : Nat) : Option Marker := do
  let ref ← member pool index
  if ref.owner != 1 then none
  else if ref.name == 2 then some .operation
  else if ref.name == 3 then some .classReification
  else none

def ldcIndex (code : Array UInt64) (inst : Instruction) : Option Nat :=
  if inst.opcode == 0x12 then byte code (inst.pc + 1)
  else if inst.opcode == 0x13 then u2 code (inst.pc + 1)
  else none

private def integerPush (code pool : Array UInt64) (inst : Instruction) : Option Int := do
  if between inst.opcode 2 8 then pure ((inst.opcode : Int) - 3)
  else if inst.opcode == 0x10 then pure (signed (← byte code (inst.pc + 1)) 256)
  else if inst.opcode == 0x11 then pure (signed (← u2 code (inst.pc + 1)) 65536)
  else
    let index ← ldcIndex code inst
    pure (signed (← poolEntry pool index 3) 4294967296)

structure Site where
  start : Nat
  endPC : Nat
  operation : Int
  identifier : Nat
  placeholderOpcode : Nat
  deriving Repr, DecidableEq

private def makeSite (code pool : Array UInt64) (operation literal placeholder : Instruction) : Option Site := do
  let value ← integerPush code pool operation
  let index ← ldcIndex code literal
  let identifier ← stringIndex pool index
  pure ⟨operation.pc, placeholder.endPC, value, identifier, placeholder.opcode⟩

inductive Event where
  | site (value : Site)
  | invalidMarker
  | classReification
  | invokeDynamic
  deriving Repr, DecidableEq

private def event (code pool : Array UInt64) (decoded : Array Instruction) (i : Nat) : Option Event := do
  let invoke ← decoded[i]?
  if invoke.opcode == 0xba then some .invokeDynamic
  else if invoke.opcode != 0xb8 then none
  else
    match ← marker pool (← u2 code (invoke.pc + 1)) with
    | .classReification => some .classReification
    | .operation =>
      let site := do
        if i < 2 then none else
          makeSite code pool (← decoded[i - 2]?) (← decoded[i - 1]?) (← decoded[i + 1]?)
      some (site.map Event.site |>.getD .invalidMarker)

def collectSites (events : List Event) : List Site :=
  events.filterMap fun
    | .site value => some value
    | _ => none

inductive Status where
  | noReification
  | supported
  | invalidMarker
  | classReification
  | invokeDynamic
  deriving Repr, DecidableEq

def status (events : List Event) (sites : List Site) : Status :=
  let needsClass := events.contains .classReification
  if sites.isEmpty && !needsClass then .noReification
  else if events.contains .invokeDynamic then .invokeDynamic
  else if events.contains .invalidMarker then .invalidMarker
  else if needsClass then .classReification
  else .supported

def eventsAt (code pool : Array UInt64) (decoded : Array Instruction)
    (indices : List Nat) : List Event :=
  indices.filterMap (event code pool decoded)

def scan (code pool : Array UInt64) : Option (Status × List Site) := do
  let decoded ← instructions code
  let events := eventsAt code pool decoded (List.range decoded.size)
  let sites := collectSites events
  pure (status events sites, sites)

theorem instruction_bounds {code pc inst} (h : instruction code pc = some inst) :
    inst.pc = pc ∧ pc < inst.endPC ∧ inst.endPC ≤ code.size := by
  unfold instruction instructionWithLimit at h
  cases hop : byte code pc with
  | none => simp [hop] at h
  | some op =>
    cases hw : width code pc op with
    | none => simp [hop, hw] at h
    | some w =>
      simp [hop, hw] at h
      obtain ⟨bounds, rfl⟩ := h
      exact ⟨rfl, by change pc < pc + w; omega, bounds.2⟩

theorem switch_alignment (pc : Nat) :
    ((pc + 4) / 4) * 4 = pc + 1 + (3 - pc % 4) := by
  omega

theorem switch_base_is_first_boundary (pc : Nat) :
    let base := ((pc + 4) / 4) * 4
    base % 4 = 0 ∧ pc < base ∧ ∀ n, n % 4 = 0 → pc < n → base ≤ n := by
  dsimp
  refine ⟨by omega, by omega, ?_⟩
  intro n aligned after
  omega

theorem switch_alignment_shift (pc blocks : Nat) :
    ((pc + 4 * blocks + 4) / 4) * 4 = ((pc + 4) / 4) * 4 + 4 * blocks := by
  omega

def fixedOpcodeWidth (op : Nat) : Option Nat :=
  if [0xb9, 0xba, 0xc8, 0xc9].contains op then some 5
  else if op == 0xc5 then some 4
  else if [0x11, 0x13, 0x14, 0x84, 0xbb, 0xbd, 0xc0, 0xc1, 0xc6, 0xc7].contains op
      || (0x99 ≤ op && op ≤ 0xa8) || (0xb2 ≤ op && op ≤ 0xb8) then some 3
  else if [0x10, 0x12, 0xa9, 0xbc].contains op
      || (0x15 ≤ op && op ≤ 0x19) || (0x36 ≤ op && op ≤ 0x3a) then some 2
  else if op ≤ 0xc9 && ![0xaa, 0xab, 0xc4].contains op then some 1
  else none

set_option maxRecDepth 8192 in
private theorem fixed_opcode_table :
    ((List.range 256).all fun op => width #[] 0 op == fixedOpcodeWidth op) = true := by
  decide

theorem fixed_width_matches_opcode_table (code : Array UInt64) (pc op : Nat) (byteOpcode : op < 256)
    (table : op ≠ 0xaa) (lookup : op ≠ 0xab) (wide : op ≠ 0xc4) :
    width code pc op = fixedOpcodeWidth op := by
  have tableEntry := List.all_eq_true.mp fixed_opcode_table op (List.mem_range.mpr byteOpcode)
  calc
    width code pc op = width #[] 0 op := by simp [width, table, lookup, wide]
    _ = fixedOpcodeWidth op := beq_iff_eq.mp tableEntry

theorem wide_width {code pc opcode} (h : byte code (pc + 1) = some opcode) :
    width code pc 0xc4 = some (if opcode = 0x84 then 6 else 4) := by
  simp [width, h]

private theorem byte_lt {code pc value} (read : byte code pc = some value) :
    value < 256 := by
  cases h : code[pc]? with
  | none => simp [byte, h] at read
  | some word =>
    by_cases fits : word ≤ 255
    · have bound : word.toNat ≤ 255 := UInt64.le_iff_toNat_le.mp fits
      simp [byte, h, fits] at read
      omega
    · simp [byte, h, fits] at read

private theorem u2_lt {code pc value} (read : u2 code pc = some value) :
    value < 65536 := by
  cases hi : byte code pc with
  | none => simp [u2, hi] at read
  | some high =>
    cases lo : byte code (pc + 1) with
    | none => simp [u2, hi, lo] at read
    | some low =>
      have hhi := byte_lt hi
      have hlo := byte_lt lo
      simp [u2, hi, lo] at read
      omega

theorem i4_from_unsigned_halves {code pc high low}
    (first : u2 code pc = some high) (second : u2 code (pc + 2) = some low) :
    i4 code pc =
      let raw : Int := (high * 65536 + low : Nat)
      some (if high < 32768 then raw else raw - 4294967296) := by
  have fits := u2_lt second
  have sign : high * 65536 + low < 2147483648 ↔ high < 32768 := by omega
  simp [i4, first, second, signed, sign]

theorem tableswitch_width (code : Array UInt64) (pc : Nat) :
    width code pc 0xaa = (do
      let padding := 3 - pc % 4
      let low ← i4 code (pc + 1 + padding + 4)
      let high ← i4 code (pc + 1 + padding + 8)
      if high < low then none else some (1 + padding + 12 + (high - low + 1).toNat * 4)) := by
  unfold width
  rw [switch_alignment pc]
  cases hlo : i4 code (pc + 1 + (3 - pc % 4) + 4) with
  | none => simp [hlo]
  | some low =>
    cases hhi : i4 code (pc + 1 + (3 - pc % 4) + 8) with
    | none => simp [hlo, hhi]
    | some high =>
      by_cases h : high < low
      · simp [hlo, hhi, h]
      · simp [hlo, hhi, h]
        omega

theorem lookupswitch_width (code : Array UInt64) (pc : Nat) :
    width code pc 0xab = (do
      let padding := 3 - pc % 4
      let pairs ← i4 code (pc + 1 + padding + 4)
      if pairs < 0 then none else some (1 + padding + 8 + pairs.toNat * 8)) := by
  unfold width
  rw [switch_alignment pc]
  cases hpairs : i4 code (pc + 1 + (3 - pc % 4) + 4) with
  | none => simp [hpairs]
  | some pairs =>
    by_cases h : pairs < 0
    · simp [hpairs, h]
    · simp [hpairs, h]
      omega

theorem instruction_rejects_invalid_width {code pc limit op}
    (opcode : byte code pc = some op) (invalid : width code pc op = none) :
    instructionWithLimit code pc limit = none := by
  simp [instructionWithLimit, opcode, invalid]

theorem instruction_rejects_missing_opcode {code pc limit} (missing : byte code pc = none) :
    instructionWithLimit code pc limit = none := by
  simp [instructionWithLimit, missing]

theorem instruction_rejects_truncated_width {code pc limit op length}
    (opcode : byte code pc = some op) (decoded : width code pc op = some length)
    (truncated : limit < pc + length) : instructionWithLimit code pc limit = none := by
  simp [instructionWithLimit, opcode, decoded, Nat.not_le.mpr truncated]

inductive Covers : Nat → List Instruction → Prop
  | empty : Covers 0 []
  | step {pc inst preceding} : Covers pc preceding →
      inst.pc = pc → pc < inst.endPC → Covers inst.endPC (preceding ++ [inst])

private theorem instructionsFrom_covers {code pc decoded fuel result}
    (initial : Covers pc decoded.toList)
    (h : instructionsFrom code pc decoded fuel = some result) :
    Covers code.size result.toList := by
  induction fuel generalizing pc decoded with
  | zero =>
    simp [instructionsFrom] at h
    obtain ⟨rfl, rfl⟩ := h
    exact initial
  | succ fuel ih =>
    by_cases atEnd : pc = code.size
    · cases atEnd
      simp [instructionsFrom] at h
      cases h
      exact initial
    · simp [instructionsFrom, atEnd, Bind.bind, Option.bind_eq_some_iff] at h
      obtain ⟨next, hnext, hrest⟩ := h
      obtain ⟨start, progresses, _⟩ := instruction_bounds hnext
      apply ih (pc := next.endPC) (decoded := decoded.push next) _ hrest
      simpa using Covers.step initial start progresses

theorem instructions_cover_code {code decoded} (h : instructions code = some decoded) :
    Covers code.size decoded.toList :=
  instructionsFrom_covers Covers.empty h

theorem member_resolves {pool index ref} (h : member pool index = some ref) :
    ∃ payload ownerName nameAndType,
      memberPayload pool index = some payload ∧
      poolEntry pool (payload / 65536) 7 = some ownerName ∧
      poolEntry pool ownerName 1 = some ref.owner ∧
      poolEntry pool (payload % 65536) 12 = some nameAndType ∧
      poolEntry pool (nameAndType / 65536) 1 = some ref.name ∧
      poolEntry pool (nameAndType % 65536) 1 = some ref.descriptor := by
  simp only [member, Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
  obtain ⟨payload, hPayload, ownerName, hOwnerName, owner, hOwner,
    nameAndType, hNameAndType, name, hName, descriptor, hDescriptor, rfl⟩ := h
  exact ⟨payload, ownerName, nameAndType, hPayload, hOwnerName, hOwner,
    hNameAndType, hName, hDescriptor⟩

theorem stringIndex_resolves {pool index utf8} (h : stringIndex pool index = some utf8) :
    poolEntry pool index 8 = some utf8 ∧ ∃ spelling, poolEntry pool utf8 1 = some spelling := by
  simp only [stringIndex, Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
  obtain ⟨ref, href, spelling, hspelling, rfl⟩ := h
  exact ⟨href, spelling, hspelling⟩

theorem ldcIndex_narrow (code pc endPC) :
    ldcIndex code ⟨pc, endPC, 0x12⟩ = byte code (pc + 1) := rfl

theorem ldcIndex_wide (code pc endPC) :
    ldcIndex code ⟨pc, endPC, 0x13⟩ = u2 code (pc + 1) := rfl

theorem site_uses_instruction_bounds {code pool operation literal placeholder site}
    (h : makeSite code pool operation literal placeholder = some site) :
    site.start = operation.pc ∧ site.endPC = placeholder.endPC ∧
    site.placeholderOpcode = placeholder.opcode := by
  simp only [makeSite, Bind.bind, Option.bind_eq_some_iff, Pure.pure, Option.some.injEq] at h
  obtain ⟨_, _, _, _, _, _, rfl⟩ := h
  exact ⟨rfl, rfl, rfl⟩

theorem collectSites_append (earlier later : List Event) :
    collectSites (earlier ++ later) = collectSites earlier ++ collectSites later :=
  List.filterMap_append

theorem sites_follow_scan_order (code pool decoded) (earlier later : List Nat) :
    collectSites (eventsAt code pool decoded (earlier ++ later)) =
      collectSites (eventsAt code pool decoded earlier) ++
      collectSites (eventsAt code pool decoded later) := by
  rw [eventsAt, List.filterMap_append, collectSites_append]
  rfl

theorem site_spans_marker {code pool operation literal placeholder site} {invoke : Instruction}
    (h : makeSite code pool operation literal placeholder = some site)
    (opEnd : operation.endPC = literal.pc) (literalEnd : literal.endPC = invoke.pc)
    (invokeEnd : invoke.endPC = placeholder.pc)
    (opProgress : operation.pc < operation.endPC)
    (literalProgress : literal.pc < literal.endPC)
    (invokeProgress : invoke.pc < invoke.endPC)
    (placeholderProgress : placeholder.pc < placeholder.endPC) :
    site.start < invoke.pc ∧ invoke.pc < invoke.endPC ∧ invoke.endPC < site.endPC := by
  obtain ⟨start, stop, _⟩ := site_uses_instruction_bounds h
  omega

theorem collectSites_keeps_duplicates (site : Site) (middle : List Event) :
    collectSites (.site site :: middle ++ [.site site]) = [site] ++ collectSites middle ++ [site] := by
  simp [collectSites]

end ParserProofs.JVMReifiedBody

namespace ParserProofs.JVMReifiedType

inductive Shape where
  | concrete
  | plainParameter
  | reifiedParameter
  | arrayWithoutArgument
  | invariantArray
  | outArray
  | inArray
  | starArray

inductive Step where
  | reject
  | accept
  | useParameter
  | visitElement
  deriving DecidableEq

def decide : Shape → Step
  | .plainParameter | .arrayWithoutArgument => .reject
  | .concrete | .inArray | .starArray => .accept
  | .reifiedParameter => .useParameter
  | .invariantArray | .outArray => .visitElement

theorem visitsElementExactlyForCovariantOrInvariantArrays (shape : Shape) :
    decide shape = .visitElement ↔ shape = .invariantArray ∨ shape = .outArray := by
  cases shape <;> simp [decide]

theorem usesMarkerExactlyAtReifiedParameter (shape : Shape) :
    decide shape = .useParameter ↔ shape = .reifiedParameter := by
  cases shape <;> simp [decide]

theorem rejectsExactlyPlainParameterOrMissingArrayArgument (shape : Shape) :
    decide shape = .reject ↔ shape = .plainParameter ∨ shape = .arrayWithoutArgument := by
  cases shape <;> simp [decide]

end ParserProofs.JVMReifiedType
end
