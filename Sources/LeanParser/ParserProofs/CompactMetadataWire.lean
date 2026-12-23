import Init.Data.List.Find
import Init.Data.UInt.Lemmas
import Std.Data.HashMap.Lemmas

/-! Compact metadata record words and string-table encoding. -/

section
namespace ParserProofs.CompactMetadataRecord

abbrev wordCount : Nat := 10
def entrySize : Nat := wordCount * 8

structure WireRecord where
  word0 : UInt64
  word1 : UInt64
  word2 : UInt64
  word3 : UInt64
  word4 : UInt64
  word5 : UInt64
  word6 : UInt64
  word7 : UInt64
  word8 : UInt64
  word9 : UInt64

def WireRecord.words (wire : WireRecord) : List UInt64 :=
  [wire.word0, wire.word1, wire.word2, wire.word3, wire.word4,
    wire.word5, wire.word6, wire.word7,
    wire.word8, wire.word9]

def pack (low high : UInt32) : UInt64 :=
  low.toUInt64 ||| (high.toUInt64 <<< 32)

def low32 (word : UInt64) : UInt32 := word.toUInt32
def high32 (word : UInt64) : UInt32 := (word >>> 32).toUInt32

-- ABI tags use Swift-side alphabetical order. The values below are v3 wire IDs.
def kindCodes : List UInt32 := [5, 11, 1, 8, 4, 10, 7, 2, 15, 14, 3, 0, 9, 6, 12, 13]
def visibilityCodes : List UInt32 := [2, 1, 3, 0]

def kindToWire (tag : UInt32) : UInt32 := kindCodes[tag.toNat]?.getD 0
def visibilityToWire (tag : UInt32) : UInt32 := visibilityCodes[tag.toNat]?.getD 0

def kindFromWire (id : UInt32) : Option Nat := kindCodes.idxOf? id
def visibilityFromWire (id : UInt32) : Option Nat := visibilityCodes.idxOf? id

abbrev absent : UInt64 := 0xffffffffffffffff

def optionalToWire (id : UInt64) : UInt32 :=
  if id == absent then 0 else id.toUInt32

def optionalFromWire (id : UInt32) : UInt64 :=
  if id == 0 then absent else id.toUInt64

def setterBits (tag : UInt64) : UInt32 :=
  if tag == absent then 0 else (visibilityToWire tag.toUInt32 + 1) <<< 18

def setterFromFlags (flags : UInt32) : Option UInt64 :=
  let id := (flags >>> 18) &&& 7
  if id == 0 then some absent else (visibilityFromWire (id - 1)).map Nat.toUInt64

def endOffset (offset length : UInt64) : Nat := offset.toNat + length.toNat

def bodyRangeValid (offset length bodySize : UInt64) : Bool :=
  length != 0 && endOffset offset length ≤ bodySize.toNat

end ParserProofs.CompactMetadataRecord
end

section
namespace ParserProofs.CompactMetadataStrings

structure Entry where
  key : String
  utf8 : ByteArray

structure Table where
  ids : Std.HashMap String Nat
  entries : Array ByteArray

def initial : Table :=
  ⟨(∅ : Std.HashMap String Nat).insert "" 0, #[ByteArray.empty]⟩

def intern (table : Table) (value : Option Entry) : Option Nat × Table :=
  match value with
  | none => (none, table)
  | some entry =>
    match table.ids[entry.key]? with
    | some index => (some index, table)
    | none =>
      let index := table.entries.size
      (some index, ⟨table.ids.insert entry.key index, table.entries.push entry.utf8⟩)

def wireIndex (index : Option Nat) : Nat := index.getD 0

@[simp] theorem absent (table : Table) : intern table none = (none, table) := rfl

theorem presentEmpty (table : Table) (h : table.ids[""]? = some 0) :
    intern table (some ⟨"", ByteArray.empty⟩) = (some 0, table) := by
  simp [intern, h]

theorem initialEmpty : initial.ids[""]? = some 0 := by
  simp [initial]

theorem wireSentinel : wireIndex none = wireIndex (some 0) := rfl

theorem duplicate (table : Table) (entry : Entry) (index : Nat)
    (h : table.ids[entry.key]? = some index) :
    intern table (some entry) = (some index, table) := by
  simp [intern, h]

theorem firstOccurrence (table : Table) (entry : Entry)
    (h : table.ids[entry.key]? = none) :
    let (index, next) := intern table (some entry)
    index = some table.entries.size ∧ next.ids[entry.key]? = index ∧
      next.entries.toList = table.entries.toList ++ [entry.utf8] := by
  simp [intern, h]

theorem preservesKnownIndex (table : Table) (value : Option Entry) (key : String)
    (index : Nat) (known : table.ids[key]? = some index) :
    (intern table value).2.ids[key]? = some index := by
  cases value with
  | none => exact known
  | some entry =>
    cases h : table.ids[entry.key]? with
    | some found => simp [intern, h, known]
    | none =>
      have different : entry.key ≠ key := by
        intro same
        rw [same, known] at h
        contradiction
      simp [intern, h, Std.HashMap.getElem?_insert, different, known]

def lengthPrefix (length : Nat) : ByteArray :=
  ⟨#[UInt8.ofNat length, UInt8.ofNat (length / 256),
     UInt8.ofNat (length / 65536), UInt8.ofNat (length / 16777216)]⟩

def readLength (bytes : ByteArray) (offset : Nat) : Nat :=
  bytes[offset]!.toNat + bytes[offset + 1]!.toNat * 256 +
    bytes[offset + 2]!.toNat * 65536 + bytes[offset + 3]!.toNat * 16777216

def encodeEntry (utf8 : ByteArray) : ByteArray := lengthPrefix utf8.size ++ utf8

def encodeTable (table : Table) : ByteArray :=
  table.entries.foldl (fun bytes utf8 => bytes ++ encodeEntry utf8) ByteArray.empty

theorem prefixIsUTF8ByteLength (utf8 : ByteArray) (h : utf8.size < 2^32) :
    readLength (lengthPrefix utf8.size) 0 = utf8.size := by
  let n := utf8.size
  change (UInt8.ofNat n).toNat + (UInt8.ofNat (n / 256)).toNat * 256 +
    (UInt8.ofNat (n / 65536)).toNat * 65536 +
    (UInt8.ofNat (n / 16777216)).toNat * 16777216 = n
  simp
  omega

theorem appendOnFirstOccurrence (table : Table) (entry : Entry)
    (h : table.ids[entry.key]? = none) :
    encodeTable (intern table (some entry)).2 = encodeTable table ++ encodeEntry entry.utf8 := by
  simp only [intern, h, encodeTable, ← Array.foldl_toList]
  rw [Array.push_eq_append, Array.toList_append, List.foldl_append]
  rfl

theorem reuseKeepsTableBytes (table : Table) (entry : Entry) (index : Nat)
    (h : table.ids[entry.key]? = some index) :
    encodeTable (intern table (some entry)).2 = encodeTable table := by
  rw [duplicate table entry index h]

end ParserProofs.CompactMetadataStrings
end
