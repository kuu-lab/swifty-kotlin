import Init.Omega
import Std.Data.HashMap.Basic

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

private def rmTakeN : Nat → List UInt8 → Option (List UInt8 × List UInt8)
  | 0, bytes => some ([], bytes)
  | _ + 1, [] => none
  | count + 1, byte :: rest =>
      match rmTakeN count rest with
      | none => none
      | some (taken, remaining) => some (byte :: taken, remaining)

private def rmParseRecord (bytes : List UInt8) : Option (RMInputRecord × List UInt8) :=
  match rmTakeN 40 bytes with
  | none => none
  | some (header, afterHeader) =>
    let kind := (rmByteAt header 0).toNat
    let flags := (rmByteAt header 1).toNat
    let arityNegative := rmBoolAt header 2
    let arityMagnitude := rmLE64At header 3
    let fieldCountPresent := rmBoolAt header 11
    let fieldCountNegative := rmBoolAt header 12
    let fieldCountMagnitude := rmLE64At header 13
    let instanceSizePresent := rmBoolAt header 21
    let instanceSizeNegative := rmBoolAt header 22
    let instanceSizeMagnitude := rmLE64At header 23
    let superPresent := rmBoolAt header 31
    let fqLen := rmLE32At header 32
    let superLen := rmLE32At header 36
    match rmTakeN fqLen afterHeader with
    | none => none
    | some (fqName, afterFQName) =>
      match rmTakeN superLen afterFQName with
      | none => none
      | some (superName, remaining) =>
        some (RMInputRecord.mk kind flags arityNegative arityMagnitude
          fieldCountPresent fieldCountNegative fieldCountMagnitude
          instanceSizePresent instanceSizeNegative instanceSizeMagnitude
          superPresent fqLen superLen fqName superName, remaining)

private def rmParseRecords : Nat → List UInt8 → List RMInputRecord → Option (List RMInputRecord)
  | 0, bytes, reversed =>
      if bytes.isEmpty then some reversed.reverse else none
  | count + 1, bytes, reversed =>
      match rmParseRecord bytes with
      | none => none
      | some (record, remaining) => rmParseRecords count remaining (record :: reversed)

def rmParseInput (recordCount : Nat) (bytes : List UInt8) : Option (List RMInputRecord) :=
  rmParseRecords recordCount bytes []

theorem rmTakeN_preserves_order_and_remainder :
    rmTakeN 3 ([1, 2, 3, 4, 5] : List UInt8) = some ([1, 2, 3], [4, 5]) ∧
      rmTakeN 6 ([1, 2, 3, 4, 5] : List UInt8) = none := by
  native_decide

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

structure RMInternState where
  strings : Array (List UInt8)
  indices : Std.HashMap (List UInt8) Nat

def rmIntern (bytes : List UInt8) (state : RMInternState) : Nat × RMInternState :=
  match state.indices.get? bytes with
  | some index => (index, state)
  | none =>
      let index := state.strings.size
      (index, ⟨state.strings.push bytes, state.indices.insert bytes index⟩)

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
  let (interned, state) := rmInternRecords records ⟨#[], {}⟩ []
  rmSerializeInterned interned state.strings.toList

theorem rmIntern_result_in_table (bytes : List UInt8) (state : RMInternState) :
    (∀ index, state.indices.get? bytes = some index → index < state.strings.size) →
      (rmIntern bytes state).1 < (rmIntern bytes state).2.strings.size := by
  intro valid
  cases found : state.indices.get? bytes with
  | some index =>
      simpa [rmIntern, found] using valid index found
  | none =>
      simp [rmIntern, found]

theorem rmIntern_reuses_existing (bytes : List UInt8) (state : RMInternState) (index : Nat)
    (found : state.indices.get? bytes = some index) :
    (rmIntern bytes state).1 = index ∧ (rmIntern bytes state).2 = state := by
  simp [rmIntern, found]

theorem rmIntern_new_is_first_append_order (bytes : List UInt8) (state : RMInternState)
    (missing : state.indices.get? bytes = none) :
    (rmIntern bytes state).1 = state.strings.size ∧
      (rmIntern bytes state).2.strings = state.strings.push bytes ∧
      (rmIntern bytes state).2.indices = state.indices.insert bytes state.strings.size := by
  simp [rmIntern, missing]

private def rmUtf8 (text : String) : List UInt8 := text.toUTF8.toList

private def rmInternOrderExample : List Nat × Array (List UInt8) := Id.run do
  let first := rmUtf8 "pkg.First"
  let second := rmUtf8 "pkg.Second"
  let mut state : RMInternState := ⟨#[], {}⟩
  let mut reversed := []
  for value in [first, second, first] do
    let (index, next) := rmIntern value state
    reversed := index :: reversed
    state := next
  return (reversed.reverse, state.strings)

theorem rmIntern_reuses_first_index_without_changing_order :
    rmInternOrderExample.1 = [0, 1, 0] ∧
      rmInternOrderExample.2.toList = [rmUtf8 "pkg.First", rmUtf8 "pkg.Second"] := by
  native_decide

theorem rmSaturate_negative (magnitude maximum : Nat) :
    rmSaturate true magnitude maximum = 0 := rfl

theorem rmSaturate_positive (magnitude maximum : Nat) :
    rmSaturate false magnitude maximum = min magnitude maximum := rfl

theorem rmHeaderBytes_length (recordCount : Nat) :
    (rmHeaderBytes recordCount).length = rmHeaderSize := rfl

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
