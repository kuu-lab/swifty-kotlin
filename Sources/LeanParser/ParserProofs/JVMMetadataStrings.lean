import Init.Data.String.Extra

namespace ParserProofs.JVMMetadataStrings

def utf16 (text : String) : Array UInt16 :=
  text.foldl (fun units ch =>
    let scalar := ch.toNat
    if scalar < 0x10000 then units.push (UInt16.ofNat scalar)
    else
      let extra := scalar - 0x10000
      (units.push (UInt16.ofNat (0xD800 + extra / 1024))).push (UInt16.ofNat (0xDC00 + extra % 1024))
  ) #[]

private def predefinedStrings : Array (Array UInt16) :=
  #[
    "Any", "Nothing", "Unit", "Throwable", "Number", "Byte", "Double", "Float", "Int",
    "Long", "Short", "Boolean", "Char", "CharSequence", "String", "Comparable", "Enum",
    "Array", "ByteArray", "DoubleArray", "FloatArray", "IntArray", "LongArray", "ShortArray",
    "BooleanArray", "CharArray", "Cloneable", "Annotation", "collections/Iterable",
    "collections/MutableIterable", "collections/Collection", "collections/MutableCollection",
    "collections/List", "collections/MutableList", "collections/Set", "collections/MutableSet",
    "collections/Map", "collections/MutableMap", "collections/Map.Entry", "collections/MutableMap.MutableEntry",
    "collections/Iterator", "collections/MutableIterator", "collections/ListIterator", "collections/MutableListIterator"
  ].map fun name => utf16 ("kotlin/" ++ name)

structure Record where
  count : Nat := 1
  literal : Option ByteArray := none
  predefined : Option Nat := none
  substring : Option (Nat × Nat) := none
  replacement : Option (Nat × Nat) := none
  operation : Nat := 0

inductive Source where
  | literal (bytes : ByteArray)
  | predefined (index : Nat)
  | raw (position : Nat)

def Record.source (record : Record) (position : Nat) : Source :=
  match record.literal, record.predefined with
  | some bytes, _ => .literal bytes
  | none, some index =>
    if index < predefinedStrings.size then .predefined index else .raw position
  | none, none => .raw position

-- Both indexed sources terminate in UTF-16 units. The wire format has no edge back to a record.
def Source.resolve (raw : Array (Array UInt16)) : Source → Option (Array UInt16)
  | .literal bytes => (String.fromUTF8? bytes).map utf16
  | .predefined index => predefinedStrings[index]?
  | .raw position => raw[position]?

structure ResolvedName where
  units : Array UInt16
  replaceNestedSeparator : Bool
  deriving DecidableEq, Repr

private def slice (units : Array UInt16) (bounds : Option (Nat × Nat)) : Array UInt16 :=
  match bounds with
  | some (start, stop) =>
    if start ≤ stop && stop ≤ units.size then units.extract start stop else units
  | none => units

private def replace (units : Array UInt16) (pair : Option (Nat × Nat)) : Array UInt16 :=
  match pair with
  | some (old, new) =>
    if old ≤ 65535 && new ≤ 65535 then
      units.map fun unit => if unit.toNat == old then UInt16.ofNat new else unit
    else units
  | none => units

def transform (record : Record) (units : Array UInt16) : ResolvedName :=
  let replaced := replace (slice units record.substring) record.replacement
  let body :=
    if record.operation == 2 && replaced.size ≥ 2 then replaced.extract 1 (replaced.size - 1)
    else replaced
  ⟨body, record.operation == 1 || record.operation == 2⟩

def resolveName (raw : Array (Array UInt16)) (record : Record) (position : Nat) :
    Option ResolvedName :=
  ((record.source position).resolve raw).map (transform record)

def resolveRecord (raw : Array (Array UInt16)) (position : Nat)
    (names : Array ResolvedName) (record : Record) : Option (Nat × Array ResolvedName) := do
  if record.count = 0 ∨ raw.size < position + record.count then none
  else
    let resolved ← (List.range' position record.count).mapM (resolveName raw record)
    return (position + record.count, names ++ resolved.toArray)

def resolve (raw : Array (Array UInt16)) (records : List Record) : Option (Array ResolvedName) := do
  let (position, names) ← records.foldlM (fun (position, names) record =>
    resolveRecord raw position names record) (0, #[])
  return names ++ (raw.extract position raw.size).map fun units => ⟨units, false⟩

theorem literal_precedes_index (record : Record) (bytes : ByteArray) (position : Nat)
    (present : record.literal = some bytes) :
    record.source position = .literal bytes := by
  simp [Record.source, present]

theorem predefined_lookup_is_terminal (raw : Array (Array UInt16)) (record : Record)
    (position index : Nat) (noLiteral : record.literal = none)
    (reference : record.predefined = some index) (inRange : index < predefinedStrings.size) :
    resolveName raw record position = predefinedStrings[index]?.map (transform record) := by
  simp [resolveName, Record.source, noLiteral, reference, inRange, Source.resolve]

theorem predefined_miss_uses_raw (record : Record) (position index : Nat)
    (noLiteral : record.literal = none) (reference : record.predefined = some index)
    (outOfRange : predefinedStrings.size ≤ index) :
    record.source position = .raw position := by
  simp [Record.source, noLiteral, reference, Nat.not_lt.mpr outOfRange]

theorem raw_out_of_range (raw : Array (Array UInt16)) (position : Nat)
    (outOfRange : raw.size ≤ position) : (Source.raw position).resolve raw = none := by
  simp [Source.resolve, Nat.not_lt.mpr outOfRange]

theorem predefined_out_of_range (raw : Array (Array UInt16)) (index : Nat)
    (outOfRange : predefinedStrings.size ≤ index) : (Source.predefined index).resolve raw = none := by
  simp [Source.resolve, Nat.not_lt.mpr outOfRange]

theorem invalid_utf8_rejected (raw : Array (Array UInt16)) (bytes : ByteArray)
    (invalid : ByteArray.validateUTF8 bytes = false) : (Source.literal bytes).resolve raw = none := by
  simp [Source.resolve, String.fromUTF8?, ByteArray.validateUTF8_eq_false_iff.mp invalid]

theorem invalid_range_rejected (raw : Array (Array UInt16)) (record : Record) (position : Nat)
    (names : Array ResolvedName) (invalid : record.count = 0 ∨ raw.size < position + record.count) :
    resolveRecord raw position names record = none := by
  simp [resolveRecord, invalid]

theorem resolve_in_record_order (raw : Array (Array UInt16)) (record : Record) (position : Nat)
    (names : Array ResolvedName) (resolved : List ResolvedName)
    (valid : ¬ (record.count = 0 ∨ raw.size < position + record.count))
    (resolution : (List.range' position record.count).mapM (resolveName raw record) = some resolved) :
    resolveRecord raw position names record = some (position + record.count, names ++ resolved.toArray) := by
  simp [resolveRecord, valid, resolution]

example : resolve #[
    utf16 "ignored", utf16 "ignored", utf16 "fallback", utf16 "tail"
  ] [
    { literal := some "xL雪@☃;z".toUTF8, predefined := some 8, substring := some (1, 6),
      replacement := some (64, 36), operation := 2 },
    { predefined := some 8 }, { predefined := some 999 }
  ] = some #[⟨utf16 "雪$☃", true⟩, ⟨utf16 "kotlin/Int", false⟩,
    ⟨utf16 "fallback", false⟩, ⟨utf16 "tail", false⟩] := by native_decide

end ParserProofs.JVMMetadataStrings
