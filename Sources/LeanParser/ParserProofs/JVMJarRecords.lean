import Std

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
  simp [localHeader, storedFields, List.drop_append_eq_append_drop, List.take_append_eq_append_take,
    List.drop_of_length_le, List.take_of_length_le,
    readLE_le _ _ crcFits, readLE_le _ _ sizeFits, readLE_le _ _ nameFits] <;> decide

theorem central_fields (entry : Entry) (offset : Nat) (fits : offset < 256 ^ 4) :
    (centralHeader entry offset).take 16 =
      [0x50, 0x4b, 1, 2, 20, 0, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0] ∧
    ((centralHeader entry offset).drop 16 |>.take 16) =
      ((localHeader entry).drop 14 |>.take 16) ∧
    readLE ((centralHeader entry offset).drop 42 |>.take 4) = offset := by
  simp [localHeader, centralHeader, storedFields, List.drop_append_eq_append_drop, List.take_append_eq_append_take,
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
  simp [endRecord, List.drop_append_eq_append_drop, List.take_append_eq_append_take,
    List.drop_of_length_le, List.take_of_length_le, readLE_le _ _ countFits,
    readLE_le _ _ sizeFits, readLE_le _ _ offsetFits] <;> decide

end ParserProofs.JVMJarRecords
