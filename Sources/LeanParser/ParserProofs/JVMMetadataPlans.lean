import Init.Data.String.Extra

section

/- Original module: JVMMetadata. -/

set_option warningAsError true

namespace ParserProofs.JVMClassSignature

def maxDepth : Nat := 64

private def identifierByte (byte : UInt8) : Bool :=
  !(".;[/<>:".toUTF8.data.contains byte)

private def identifierEnd (bytes : ByteArray) (start : Nat) : Nat → Nat
  | 0 => start
  | fuel + 1 =>
    if (bytes[start]?).any identifierByte then identifierEnd bytes (start + 1) fuel
    else start

theorem identifierEnd_extent (bytes : ByteArray) (start fuel : Nat) :
    let stop := identifierEnd bytes start fuel
    start ≤ stop ∧ stop ≤ start + fuel ∧
    (∀ i, start ≤ i → i < stop → (bytes[i]?).any identifierByte = true) ∧
    (stop = start + fuel ∨ (bytes[stop]?).any identifierByte = false) := by
  induction fuel generalizing start with
  | zero =>
    simp [identifierEnd]
    intro i hLow hHigh
    omega
  | succ fuel ih =>
    simp only [identifierEnd]
    split
    · rename_i h
      obtain ⟨hStart, hStop, hBytes, hEnd⟩ := ih (start + 1)
      refine ⟨by omega, by omega, ?_, ?_⟩
      · intro i hLow hHigh
        by_cases he : i = start
        · simpa [he] using h
        · exact hBytes i (by omega) hHigh
      · rcases hEnd with he | he
        · exact Or.inl (by omega)
        · exact Or.inr he
    · rename_i h
      exact ⟨Nat.le_refl start, by omega, fun _ hLow hHigh => (by omega),
        Or.inr (Bool.eq_false_iff.mpr h)⟩

private def identifier (bytes : ByteArray) (start : Nat) : Option Nat :=
  let stop := identifierEnd bytes start (bytes.size - start)
  if start < stop then some stop else none

private def primitive (byte : UInt8) : Bool :=
  "BCDFIJSZ".toUTF8.data.contains byte

structure Terminated (bytes : ByteArray) where
  semicolon : Nat
  atSemicolon : bytes[semicolon]? = some 59

private def terminate (bytes : ByteArray) (index : Nat) : Option (Terminated bytes) :=
  if h : bytes[index]? = some 59 then some ⟨index, h⟩ else none

private def typeVariable (bytes : ByteArray) (start : Nat) : Option (Terminated bytes) := do
  terminate bytes (← identifier bytes (start + 1))

private def typeArguments (bytes : ByteArray) (reference : Nat → Option Nat)
    (cursor : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 => do
    match bytes[cursor]? with
    | some 62 => return cursor + 1
    | some 42 => typeArguments bytes reference (cursor + 1) fuel
    | some byte =>
      let start := if byte == 43 || byte == 45 then cursor + 1 else cursor
      typeArguments bytes reference (← reference start) fuel
    | none => none

structure ClassExtent (bytes : ByteArray) where
  ending : Terminated bytes
  firstArguments : Option Nat

private def classSegments (bytes : ByteArray) (reference : Nat → Option Nat)
    (cursor : Nat) (inPackage : Bool) (firstArguments : Option Nat) :
    Nat → Option (ClassExtent bytes)
  | 0 => none
  | fuel + 1 => do
    let boundary ← identifier bytes cursor
    if bytes[boundary]? == some 47 then
      if inPackage then classSegments bytes reference (boundary + 1) true none fuel else none
    else
      let (ending, firstArguments) ←
        if bytes[boundary]? == some 60 then do
          let start := boundary + 1
          if bytes[start]? == some 62 then none else
            let ending ← typeArguments bytes reference start (bytes.size - start)
            pure (ending, firstArguments.or (some boundary))
        else pure (boundary, firstArguments)
      if bytes[ending]? == some 46 then
        classSegments bytes reference (ending + 1) false firstArguments fuel
      else
        return ⟨← terminate bytes ending, firstArguments⟩

def referenceEnd (bytes : ByteArray) (start : Nat) : Nat → Option Nat
  | 0 => none
  | room + 1 => do
    match bytes[start]? with
    | some 76 =>
      let extent ← classSegments bytes (fun next => referenceEnd bytes next room)
        (start + 1) true none (bytes.size - start)
      return extent.ending.semicolon + 1
    | some 84 => return (← typeVariable bytes start).semicolon + 1
    | some 91 =>
      if room == 0 then none
      else if (bytes[start + 1]?).any primitive then some (start + 2)
      else referenceEnd bytes (start + 1) room
    | _ => none

theorem referenceEnd_depth_exhausted (bytes : ByteArray) (start : Nat) :
    referenceEnd bytes start 0 = none := rfl

theorem referenceEnd_typeVariable_terminated (bytes : ByteArray) (start stop : Nat)
    (hLead : bytes[start]? = some 84) (h : referenceEnd bytes start (room + 1) = some stop) :
    bytes[stop - 1]? = some 59 := by
  simp only [referenceEnd, hLead] at h
  cases hType : typeVariable bytes start with
  | none => simp [hType] at h
  | some t =>
    simp [hType] at h
    rw [← h, Nat.add_sub_cancel]
    exact t.atSemicolon

theorem referenceEnd_class_terminated (bytes : ByteArray) (start stop room : Nat)
    (hLead : bytes[start]? = some 76) (h : referenceEnd bytes start (room + 1) = some stop) :
    bytes[stop - 1]? = some 59 := by
  simp only [referenceEnd, hLead] at h
  cases hClass : classSegments bytes (fun next => referenceEnd bytes next room)
      (start + 1) true none (bytes.size - start) with
  | none => simp [hClass] at h
  | some extent =>
    simp [hClass] at h
    rw [← h, Nat.add_sub_cancel]
    exact extent.ending.atSemicolon

theorem referenceEnd_primitive_array (bytes : ByteArray) (start room : Nat)
    (hLead : bytes[start]? = some 91) (hElement : (bytes[start + 1]?).any primitive = true) :
    referenceEnd bytes start (room + 2) = some (start + 2) := by
  simp [referenceEnd, hLead, hElement]

theorem referenceEnd_primitive_rejected (bytes : ByteArray) (start room : Nat) (byte : UInt8)
    (hByte : bytes[start]? = some byte) (hPrimitive : primitive byte = true) :
    referenceEnd bytes start (room + 1) = none := by
  simp only [referenceEnd, hByte]
  have hClass : primitive (76 : UInt8) = false := by decide +kernel
  have hVariable : primitive (84 : UInt8) = false := by decide +kernel
  have hArray : primitive (91 : UInt8) = false := by decide +kernel
  split <;> simp_all

inductive Part where
  | parameter (start stop : Nat)
  | bound (start stop : Nat)
  | supertype (start stop : Nat) (firstArguments : Option Nat)
  deriving DecidableEq, Repr

private def appendBound (bytes : ByteArray) (start : Nat) (parts : Array Part) :
    Option (Nat × Array Part) := do
  let stop ← referenceEnd bytes start maxDepth
  return (stop, parts.push (.bound start stop))

private def interfaceBounds (bytes : ByteArray) (cursor : Nat) (parts : Array Part) :
    Nat → Option (Nat × Array Part)
  | 0 => none
  | fuel + 1 => do
    if bytes[cursor]? == some 58 then
      let (next, parts) ← appendBound bytes (cursor + 1) parts
      interfaceBounds bytes next parts fuel
    else return (cursor, parts)

theorem interfaceBounds_preserve_order (bytes : ByteArray) (cursor stop fuel : Nat) (parts : Array Part)
    (hColon : bytes[cursor]? = some 58)
    (hBound : referenceEnd bytes (cursor + 1) maxDepth = some stop) :
    interfaceBounds bytes cursor parts (fuel + 1) =
      interfaceBounds bytes stop (parts.push (.bound (cursor + 1) stop)) fuel := by
  simp [interfaceBounds, appendBound, hColon, hBound]

private def beginsClassBound (bytes : ByteArray) (start : Nat) : Bool :=
  match bytes[start]? with
  | some 91 => true
  | some 76 | some 84 =>
    let nameEnd := identifierEnd bytes start (bytes.size - start)
    bytes[nameEnd]? != some 58
  | _ => false

private def parameters (bytes : ByteArray) (cursor : Nat) (parts : Array Part) :
    Nat → Option (Nat × Array Part)
  | 0 => none
  | fuel + 1 => do
    let stop ← identifier bytes cursor
    if bytes[stop]? != some 58 then none else
      let parts := parts.push (.parameter cursor stop)
      let afterColon := stop + 1
      let (next, parts) ←
        if beginsClassBound bytes afterColon then appendBound bytes afterColon parts
        else pure (afterColon, parts)
      let (next, parts) ← interfaceBounds bytes next parts (bytes.size - next + 1)
      if bytes[next]? == some 62 then return (next + 1, parts)
      else parameters bytes next parts fuel

structure Scanned (bytes : ByteArray) where
  parts : Array Part
  atEnd : bytes[bytes.size - 1]? = some 59

private def supertypes (bytes : ByteArray) (cursor : Nat) (parts : Array Part) :
    Nat → Option (Scanned bytes)
  | 0 => none
  | fuel + 1 => do
    if bytes[cursor]? != some 76 then none else
      let extent ← classSegments bytes (fun start => referenceEnd bytes start (maxDepth - 1))
        (cursor + 1) true none (bytes.size - cursor)
      let last := extent.ending.semicolon
      let next := last + 1
      let parts := parts.push (.supertype cursor next extent.firstArguments)
      if h : next = bytes.size then
        have hl : bytes.size - 1 = last := by omega
        return ⟨parts, hl ▸ extent.ending.atSemicolon⟩
      else supertypes bytes next parts fuel

def scan (bytes : ByteArray) : Option (Scanned bytes) := do
  let (cursor, parts) ←
    if bytes[0]? == some 60 then parameters bytes 1 #[] bytes.size
    else pure (0, #[])
  supertypes bytes cursor parts (bytes.size - cursor)

theorem rejectsUnterminatedSignature (bytes : ByteArray)
    (h : bytes[bytes.size - 1]? ≠ some 59) : scan bytes = none := by
  cases hs : scan bytes with
  | none => rfl
  | some result => exact (h result.atEnd).elim

private def parts (signature : String) : Option (Array Part) :=
  (scan signature.toUTF8).map Scanned.parts

theorem orderedClassAndInterfaceBounds :
    parts "<T:LA;:LB;U::LC;>LD<TT;>;LE<TU;>;" =
      some #[.parameter 1 2, .bound 3 6, .bound 7 10, .parameter 10 11, .bound 13 16,
        .supertype 17 25 (some 19), .supertype 25 33 (some 27)] := by decide +kernel

theorem unicodeIdentifierAndWildcardArray :
    parts "<型:>L包<+[I-[[J*>;" =
      some #[.parameter 1 4, .supertype 6 21 (some 10)] := by decide +kernel

theorem unclosedTypeArgumentsRejected :
    parts "LFoo<Ljava/lang/String;" = none := by decide +kernel

theorem primitiveWildcardRejected :
    parts "LFoo<+I>;" = none := by decide +kernel

end ParserProofs.JVMClassSignature

namespace JVMMetadataIndexedTypes

inductive Reference where
  | inline (id : Nat)
  | indexed (id : Nat)
  deriving DecidableEq

structure Shape (Payload : Type) where
  payload : Payload
  explicitlyNullable : Bool
  children : List Reference

def maxDepth : Nat := 64

def enter (tableSize firstNullable : Nat) (path : List Nat) :
    Reference → Option (Bool × List Nat)
  | .inline _ => some (false, path)
  | .indexed index =>
    if index < tableSize ∧ index ∉ path then
      some (decide (firstNullable ≤ index), index :: path)
    else none

def expand [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result)
    (tableSize firstNullable : Nat) :
    Nat → List Nat → Reference → OptionT m Result
  | 0, _, _ => failure
  | fuel + 1, path, reference => do
    let some (inheritedNullable, path) := enter tableSize firstNullable path reference
      | failure
    let node ← load reference
    let children ← node.children.mapM (expand load build tableSize firstNullable fuel path)
    build node.payload (node.explicitlyNullable || inheritedNullable) children

theorem rejectsExhaustedDepth [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result) :
    expand load build tableSize firstNullable 0 path reference = failure := rfl

theorem rejectsCycle [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result)
    (ancestor : index ∈ path) :
    expand load build tableSize firstNullable (fuel + 1) path (.indexed index) = failure := by
  simp [expand, enter, ancestor]

theorem rejectsOutOfBounds [Monad m] (load : Reference → OptionT m (Shape Payload))
    (build : Payload → Bool → List Result → OptionT m Result)
    (invalid : tableSize ≤ index) :
    expand load build tableSize firstNullable (fuel + 1) path (.indexed index) = failure := by
  simp [expand, enter, Nat.not_lt_of_ge invalid]

inductive Expanded (Payload : Type) where
  | node (payload : Payload) (nullable : Bool) (children : List (Expanded Payload))

def resolve (load : Reference → Option (Shape Payload)) (tableSize firstNullable : Nat)
    (fuel : Nat) (path : List Nat) (reference : Reference) : Option (Expanded Payload) :=
  (expand (m := Id) (fun ref => (load ref : OptionT Id (Shape Payload)))
    (fun payload nullable children => pure (.node payload nullable children))
    tableSize firstNullable fuel path reference).run

theorem expansionPreservesShape {Payload : Type} {load : Reference → Option (Shape Payload)}
    {shape : Shape Payload}
    (permitted : enter tableSize firstNullable path reference = some (inheritedNullable, nextPath))
    (loaded : load reference = some shape) :
    resolve load tableSize firstNullable (fuel + 1) path reference =
      ((shape.children.mapM (m := OptionT Id) (resolve load tableSize firstNullable fuel nextPath)).run).map
        (Expanded.node shape.payload (shape.explicitlyNullable || inheritedNullable)) := by
  simp only [resolve, expand, permitted]
  change (do
    let node ← (load reference : OptionT Id (Shape Payload))
    let children ← node.children.mapM _
    pure (Expanded.node node.payload (node.explicitlyNullable || inheritedNullable) children)
    : OptionT Id (Expanded Payload)).run = _
  rw [loaded]
  simp only [bind, OptionT.bind, OptionT.mk, OptionT.run, pure, OptionT.pure]
  rfl

theorem indexedExpansionPreservesShape
    (inBounds : index < tableSize) (fresh : index ∉ path)
    (loaded : load (.indexed index) = some shape) :
    resolve load tableSize firstNullable (fuel + 1) path (.indexed index) =
      ((shape.children.mapM (m := OptionT Id) (resolve load tableSize firstNullable fuel (index :: path))).run).map
        (Expanded.node shape.payload (shape.explicitlyNullable || decide (firstNullable ≤ index))) :=
  expansionPreservesShape (by simp [enter, inBounds, fresh]) loaded

end JVMMetadataIndexedTypes

namespace ParserProofs.JVMMetadataMemberSignature

inductive Eligibility where
  | hidden
  | explicitOnly
  | explicitOrInferred
  deriving DecidableEq

def sourceVisible (flags : UInt32) : Bool :=
  let visibility := (flags >>> 1) &&& 7
  visibility == 2 || visibility == 3

def suspendFunction (flags : UInt32) : Bool :=
  (flags &&& (8192 : UInt32)) != 0

def eligibility (flags : UInt32) (hasReceiver : Bool) : Eligibility :=
  if !sourceVisible flags then .hidden
  else if hasReceiver || suspendFunction flags then .explicitOnly
  else .explicitOrInferred

theorem hidden_skips_signature (flags : UInt32) (hasReceiver : Bool)
    (h : sourceVisible flags = false) :
    eligibility flags hasReceiver = .hidden := by
  simp [eligibility, h]

theorem receiver_or_suspend_allows_explicit_only (flags : UInt32) (hasReceiver : Bool)
    (visible : sourceVisible flags = true) (blocked : (hasReceiver || suspendFunction flags) = true) :
    eligibility flags hasReceiver = .explicitOnly := by
  simp [eligibility, visible, blocked]

theorem plain_visible_member_allows_inference (flags : UInt32)
    (visible : sourceVisible flags = true) (regular : suspendFunction flags = false) :
    eligibility flags false = .explicitOrInferred := by
  simp [eligibility, visible, regular]

end ParserProofs.JVMMetadataMemberSignature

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

-- Used to size the generated transport's variable output from the same table.
def predefinedStringMaxUnits : Nat :=
  predefinedStrings.foldl (fun maximum units => max maximum units.size) 0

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

end ParserProofs.JVMMetadataStrings

/-! MD5-derived JVM value-class method-name suffixes. -/
namespace ParserProofs.JVMNameHash

abbrev JHBytes := List UInt8

structure JHState where
  a : UInt32
  b : UInt32
  c : UInt32
  d : UInt32
  deriving DecidableEq

def jhInitialState : JHState :=
  { a := 0x67452301, b := 0xefcdab89, c := 0x98badcfe, d := 0x10325476 }

private def jhConstants : Array UInt32 := #[3614090360,3905402710,606105819,3250441966,4118548399,1200080426,2821735955,4249261313,1770035416,2336552879,4294925233,2304563134,1804603682,4254626195,2792965006,1236535329,4129170786,3225465664,643717713,3921069994,3593408605,38016083,3634488961,3889429448,568446438,3275163606,4107603335,1163531501,2850285829,4243563512,1735328473,2368359562,4294588738,2272392833,1839030562,4259657740,2763975236,1272893353,4139469664,3200236656,681279174,3936430074,3572445317,76029189,3654602809,3873151461,530742520,3299628645,4096336452,1126891415,2878612391,4237533241,1700485571,2399980690,4293915773,2240044497,1873313359,4264355552,2734768916,1309151649,4149444226,3174756917,718787259,3951481745]

private def jhShifts : Array UInt32 := #[7,12,17,22,7,12,17,22,7,12,17,22,7,12,17,22,5,9,14,20,5,9,14,20,5,9,14,20,5,9,14,20,4,11,16,23,4,11,16,23,4,11,16,23,4,11,16,23,6,10,15,21,6,10,15,21,6,10,15,21,6,10,15,21]

private def asciiBytes (text : String) : JHBytes :=
  text.toUTF8.toList

/-- Append the MD5 bit padding and the 64-bit little-endian bit length. -/
def jhPad (bytes : JHBytes) : Array UInt8 := Id.run do
  let bitLength := UInt64.ofNat (bytes.length * 8)
  let zeroCount := (119 - bytes.length % 64) % 64
  let mut padded := bytes.toArray.push 128 ++ Array.replicate zeroCount 0
  for i in List.range 8 do
    padded := padded.push (((bitLength >>> UInt64.ofNat (i * 8)) &&& 255).toUInt8)
  return padded

private def jhBlockWords (bytes : Array UInt8) (offset : Nat) : Array UInt32 := Id.run do
  let mut words : Array UInt32 := Array.replicate 16 0
  for i in List.range 16 do
    let position := offset + 4 * i
    let word := bytes[position]!.toUInt32 |||
      (bytes[position + 1]!.toUInt32 <<< 8) |||
      (bytes[position + 2]!.toUInt32 <<< 16) |||
      (bytes[position + 3]!.toUInt32 <<< 24)
    words := words.set! i word
  return words

private def jhRotateLeft (value : UInt32) (shift : UInt32) : UInt32 :=
  (value <<< shift) ||| (value >>> (32 - shift))

private def jhCompress (state : JHState) (words : Array UInt32) : JHState := Id.run do
  let mut a := state.a
  let mut b := state.b
  let mut c := state.c
  let mut d := state.d
  for i in List.range 64 do
    let (f, g) :=
      if i < 16 then
        ((b &&& c) ||| ((~~~b) &&& d), i)
      else if i < 32 then
        ((d &&& b) ||| ((~~~d) &&& c), (5 * i + 1) % 16)
      else if i < 48 then
        (b ^^^ c ^^^ d, (3 * i + 5) % 16)
      else
        (c ^^^ (b ||| (~~~d)), (7 * i) % 16)
    let x := a + f + jhConstants[i]! + words[g]!
    let previousD := d
    d := c
    c := b
    b := b + jhRotateLeft x jhShifts[i]!
    a := previousD
  return { a := state.a + a, b := state.b + b, c := state.c + c, d := state.d + d }

private def jhWordBytes (word : UInt32) : List UInt8 :=
  [word.toUInt8, (word >>> 8).toUInt8, (word >>> 16).toUInt8, (word >>> 24).toUInt8]

/-- The 16-byte little-endian MD5 digest. All arithmetic is UInt32 arithmetic. -/
def jhDigest (input : JHBytes) : List UInt8 := Id.run do
  let padded := jhPad input
  let mut state := jhInitialState
  for block in List.range (padded.size / 64) do
    state := jhCompress state (jhBlockWords padded (block * 64))
  return jhWordBytes state.a ++ jhWordBytes state.b ++ jhWordBytes state.c ++ jhWordBytes state.d

private def jhBase64UrlByte (index : Nat) : UInt8 :=
  if index < 26 then
    UInt8.ofNat (65 + index)
  else if index < 52 then
    UInt8.ofNat (97 + index - 26)
  else if index < 62 then
    UInt8.ofNat (48 + index - 52)
  else if index == 62 then
    45
  else
    95

private def jhSixBits (byte : UInt8) : Nat := byte.toNat % 64

/-- Encode exactly five bytes as seven padding-free URL-safe Base64 bytes. -/
def jhEncodeFirstFive (bytes : List UInt8) : List UInt8 :=
  match bytes with
  | [b0, b1, b2, b3, b4] =>
    let n0 := b0.toNat / 4
    let n1 := (b0.toNat % 4) * 16 + b1.toNat / 16
    let n2 := (b1.toNat % 16) * 4 + b2.toNat / 64
    let n3 := jhSixBits b2
    let n4 := b3.toNat / 4
    let n5 := (b3.toNat % 4) * 16 + b4.toNat / 16
    let n6 := (b4.toNat % 16) * 4
    [jhBase64UrlByte n0, jhBase64UrlByte n1, jhBase64UrlByte n2, jhBase64UrlByte n3,
      jhBase64UrlByte n4, jhBase64UrlByte n5, jhBase64UrlByte n6]
  | _ => []

/-- The JVM ABI suffix: URL-safe unpadded Base64 of the first five MD5 bytes. -/
def jhSuffix (input : JHBytes) : List UInt8 :=
  jhEncodeFirstFive ((jhDigest input).take 5)

theorem jhSuffix_is_base64url_first_five_md5_bytes (input : JHBytes) :
    jhSuffix input = jhEncodeFirstFive ((jhDigest input).take 5) := by
  rfl

theorem jhMd5_empty_digest :
    jhDigest [] =
      [0xd4, 0x1d, 0x8c, 0xd9, 0x8f, 0x00, 0xb2, 0x04,
       0xe9, 0x80, 0x09, 0x98, 0xec, 0xf8, 0x42, 0x7e] := by
  decide +kernel

theorem jhMd5_abc_digest :
    jhDigest (asciiBytes "abc") =
      [0x90, 0x01, 0x50, 0x98, 0x3c, 0xd2, 0x4f, 0xb0,
       0xd6, 0x96, 0x3f, 0x7d, 0x28, 0xe1, 0x7f, 0x72] := by
  decide +kernel

theorem jhSuffix_empty_concrete :
    jhSuffix [] = asciiBytes "1B2M2Y8" := by
  decide +kernel

theorem jhSuffix_unicode_concrete :
    jhSuffix (asciiBytes "é") = asciiBytes "Zt3Nl88" := by
  decide +kernel

end ParserProofs.JVMNameHash

end

section

/- Original module: JVMMetadataFunctionPlans. -/

/-! Function signature layout and contract encoding decisions for JVM metadata. -/

namespace ParserProofs.JVMMetadataContract

inductive Effect where
  | normalReturn (parameterReference : Nat)
  | callsInPlace (parameterReference invocation : Nat)
  deriving DecidableEq, Repr

def invocation : Nat → Option Nat
  | 1 => some 0
  | 2 => some 1
  | 3 => some 2
  | _ => none

def normalReturn (parameterCount condition : Nat) : Option Effect :=
  if condition < parameterCount then some (.normalReturn (condition + 1)) else none

def plan (parameterCount condition : Nat) (calls : List (Nat × Nat)) : List Effect :=
  (normalReturn parameterCount condition).toList ++
    (calls.mergeSort (fun a b => a.1 ≤ b.1)).filterMap fun (parameter, kind) =>
      (invocation kind).map fun invocationKind => .callsInPlace (parameter + 1) invocationKind

theorem normalReturn_outOfRange (parameterCount condition : Nat)
    (h : parameterCount ≤ condition) : normalReturn parameterCount condition = none := by
  simp [normalReturn, Nat.not_lt.mpr h]

theorem noEffects : plan 1 1 [(0, 0)] = [] := by decide +kernel

theorem effectsInMetadataOrder :
    plan 5 2 [(4, 3), (1, 2), (0, 0), (3, 1)] =
      [.normalReturn 3, .callsInPlace 2 1, .callsInPlace 4 0, .callsInPlace 5 2] := by
  have sorted : ([(4, 3), (1, 2), (0, 0), (3, 1)] : List (Nat × Nat)).mergeSort
      (fun a b => a.1 ≤ b.1) = [(0, 0), (1, 2), (3, 1), (4, 3)] := by
    simp [List.mergeSort]
  unfold plan
  rw [sorted]
  decide +kernel

end ParserProofs.JVMMetadataContract

namespace ParserProofs.JVMMetadataFunctionLayout

inductive ArgumentGroup where
  | context
  | receiver
  | values
  | result
  | continuation
  | nullableAny
  deriving DecidableEq

def ArgumentGroup.code : ArgumentGroup → UInt64
  | .context => 0
  | .receiver => 1
  | .values => 2
  | .result => 3
  | .continuation => 4
  | .nullableAny => 5

def ArgumentGroup.size (contextCount valueCount : Nat) : ArgumentGroup → Nat
  | .context => contextCount
  | .values => valueCount
  | _ => 1

def argumentGroups (hasReceiver isSuspend : Bool) : List ArgumentGroup :=
  [.context] ++ (if hasReceiver then [.receiver] else []) ++ [.values] ++
    (if isSuspend then [.continuation, .nullableAny] else [.result])

def arity (contextCount valueCount : Nat) (hasReceiver isSuspend : Bool) : Nat :=
  contextCount + valueCount + (if hasReceiver then 1 else 0) + (if isSuspend then 1 else 0)

def flags (isSuspend : Bool) : UInt64 := if isSuspend then 1 else 0

theorem argumentCount (contextCount valueCount : Nat) (hasReceiver isSuspend : Bool) :
    ((argumentGroups hasReceiver isSuspend).map (ArgumentGroup.size contextCount valueCount)).sum =
      arity contextCount valueCount hasReceiver isSuspend + 1 := by
  cases hasReceiver <;> cases isSuspend <;>
    simp [argumentGroups, ArgumentGroup.size, arity] <;> omega

theorem suspendSuffix (hasReceiver : Bool) :
    (argumentGroups hasReceiver true).dropLast.getLast? = some .continuation ∧
      (argumentGroups hasReceiver true).getLast? = some .nullableAny := by
  cases hasReceiver <;> decide

theorem ordinarySuffix (hasReceiver : Bool) :
    (argumentGroups hasReceiver false).getLast? = some .result := by
  cases hasReceiver <;> decide

end ParserProofs.JVMMetadataFunctionLayout

end
