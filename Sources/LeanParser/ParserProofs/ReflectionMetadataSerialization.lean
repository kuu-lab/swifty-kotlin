import Init.Omega
import Std.Data.HashMap.Lemmas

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
