import Std.Data.HashMap.Lemmas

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
