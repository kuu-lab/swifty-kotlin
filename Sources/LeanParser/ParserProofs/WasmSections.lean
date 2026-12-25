import ParserProofs.BinaryWireEncoding

set_option warningAsError true

namespace ParserProofs.WasmCodeDataSections

open ParserProofs.LEB128

private def bytes (buffer : ByteArray) : List UInt8 := buffer.data.toList

private def lebBytes (encoded : List Nat) : List UInt8 := encoded.map UInt8.ofNat

private def appendLEB (out : ByteArray) (encoded : List Nat) : ByteArray :=
  encoded.foldl (fun buffer byte => buffer.push (UInt8.ofNat byte)) out

private def defaultBody : ByteArray := ⟨#[0, 0x0B]⟩

private def appendFrame (out payload : ByteArray) : ByteArray :=
  appendLEB out (encodeUnsigned payload.size) ++ payload

private def appendBody (out : ByteArray) (body : Option ByteArray) : ByteArray :=
  appendFrame out (body.getD defaultBody)

private def appendSegment (out : ByteArray) (segment : Int × ByteArray) : ByteArray :=
  let offset := appendLEB ((out.push 0).push 0x41) (encodeSigned segment.1)
  appendFrame (offset.push 0x0B) segment.2

def encodeCode (bodies : List (Option ByteArray)) : ByteArray :=
  bodies.foldl appendBody (appendLEB ByteArray.empty (encodeUnsigned bodies.length))

def encodeData (segments : List (Int × ByteArray)) : Option ByteArray :=
  if segments.isEmpty then none
  else some (segments.foldl appendSegment (appendLEB ByteArray.empty (encodeUnsigned segments.length)))

private theorem bytes_push (out : ByteArray) (b : UInt8) :
    bytes (out.push b) = bytes out ++ [b] := by
  cases out
  simp [bytes, ByteArray.push]

private theorem bytes_append (out payload : ByteArray) :
    bytes (out ++ payload) = bytes out ++ bytes payload := by
  simp [bytes, ByteArray.data_append]

private theorem bytes_appendLEB (out : ByteArray) (encoded : List Nat) :
    bytes (appendLEB out encoded) = bytes out ++ lebBytes encoded := by
  induction encoded generalizing out with
  | nil => simp [appendLEB, lebBytes]
  | cons byte rest ih =>
    change bytes (appendLEB (out.push (UInt8.ofNat byte)) rest) = bytes out ++ lebBytes (byte :: rest)
    simp [lebBytes, ih, bytes_push, List.append_assoc]

private theorem byteLength (payload : ByteArray) : payload.size = (bytes payload).length := by
  cases payload
  simp [bytes, ByteArray.size]

private def frame (payload : List UInt8) : List UInt8 :=
  lebBytes (encodeUnsigned payload.length) ++ payload

private def bodyBytes (body : Option ByteArray) : List UInt8 :=
  match body with
  | none => [0, 0x0B]
  | some body => bytes body

private def segmentBytes (segment : Int × ByteArray) : List UInt8 :=
  [0, 0x41] ++ lebBytes (encodeSigned segment.1) ++ [0x0B] ++ frame (bytes segment.2)

-- Transport only framing bytes across the ABI. The existing contiguous
-- payload needs no copy into or out of Lean.
def sectionPrefix (count : Nat) : List UInt8 :=
  lebBytes (encodeUnsigned count)

def bodyPrefix : Option Nat → List UInt8
  | none => frame (bodyBytes none)
  | some length => lebBytes (encodeUnsigned length)

def segmentPrefix (offset : Int) (length : Nat) : List UInt8 :=
  [0, 0x41] ++ lebBytes (encodeSigned offset) ++ [0x0B] ++ lebBytes (encodeUnsigned length)

theorem bodyPrefix_present (payload : ByteArray) :
    bodyPrefix (some payload.size) ++ bytes payload = frame (bodyBytes (some payload)) := by
  simp [bodyPrefix, frame, bodyBytes, byteLength]

theorem bodyPrefix_missing : bodyPrefix none = frame (bodyBytes none) := rfl

theorem segmentPrefix_payload (segment : Int × ByteArray) :
    segmentPrefix segment.1 segment.2.size ++ bytes segment.2 = segmentBytes segment := by
  simp [segmentPrefix, segmentBytes, frame, byteLength, List.append_assoc]

private theorem bytes_appendFrame (out payload : ByteArray) :
    bytes (appendFrame out payload) = bytes out ++ frame (bytes payload) := by
  simp [appendFrame, frame, bytes_append, bytes_appendLEB, byteLength, List.append_assoc]

private theorem bytes_appendBody (out : ByteArray) (body : Option ByteArray) :
    bytes (appendBody out body) = bytes out ++ frame (bodyBytes body) := by
  cases body with
  | none =>
    change bytes (appendFrame out defaultBody) = bytes out ++ frame [0, 0x0B]
    rw [bytes_appendFrame]
    rfl
  | some body => exact bytes_appendFrame out body

private theorem bytes_appendSegment (out : ByteArray) (segment : Int × ByteArray) :
    bytes (appendSegment out segment) = bytes out ++ segmentBytes segment := by
  simp [appendSegment, segmentBytes, bytes_appendFrame, bytes_appendLEB, bytes_push, List.append_assoc]

private theorem bytes_foldl (append : ByteArray → α → ByteArray) (render : α → List UInt8)
    (step : ∀ out item, bytes (append out item) = bytes out ++ render item)
    (out : ByteArray) (items : List α) :
    bytes (items.foldl append out) = bytes out ++ items.flatMap render := by
  induction items generalizing out with
  | nil => simp
  | cons item items ih => simp [ih, step, List.append_assoc]

theorem code_payload (bodies : List (Option ByteArray)) :
    bytes (encodeCode bodies) =
      lebBytes (encodeUnsigned bodies.length) ++ bodies.flatMap (frame ∘ bodyBytes) := by
  rw [encodeCode, bytes_foldl appendBody (frame ∘ bodyBytes) bytes_appendBody, bytes_appendLEB]
  rfl

theorem missing_body_frame : frame (bodyBytes none) = [2, 0, 0x0B] := by decide +kernel

theorem present_empty_body_frame : frame (bodyBytes (some ByteArray.empty)) = [0] := by decide +kernel

theorem data_section_absent : encodeData [] = none := rfl

theorem data_payload (segment : Int × ByteArray) (rest : List (Int × ByteArray)) :
    (encodeData (segment :: rest)).map bytes =
      some (lebBytes (encodeUnsigned (segment :: rest).length) ++
        (segment :: rest).flatMap segmentBytes) := by
  change some (bytes ((segment :: rest).foldl appendSegment
      (appendLEB ByteArray.empty (encodeUnsigned (segment :: rest).length)))) = _
  rw [bytes_foldl appendSegment segmentBytes bytes_appendSegment, bytes_appendLEB]
  rfl

private theorem unsigned_bytes_recover (n : Nat) :
    (lebBytes (encodeUnsigned n)).map UInt8.toNat = encodeUnsigned n := by
  induction n using encodeUnsigned.induct with
  | case1 n copy small =>
    rw [encodeUnsigned.eq_1, ite_eq_left small]
    simp [lebBytes, Nat.mod_eq_of_lt (show n < 256 by omega)]
  | case2 n copy large ih =>
    rw [encodeUnsigned.eq_1, ite_eq_right large]
    have byteBound : n % 128 + 128 < 256 := by omega
    simp [lebBytes, UInt8.toNat_ofNat, Nat.mod_eq_of_lt byteBound] at ih ⊢
    exact ih

private theorem signed_bytes_recover (n : Int) :
    (lebBytes (encodeSigned n)).map UInt8.toNat = encodeSigned n := by
  induction n using encodeSigned.induct with
  | case1 n copy chunk next terminal =>
    rw [encodeSigned.eq_1, ite_eq_left terminal]
    simp [lebBytes, Nat.mod_eq_of_lt (show (n % 128).toNat < 256 by omega)]
  | case2 n copy chunk next nonterminal ih =>
    rw [encodeSigned.eq_1, ite_eq_right nonterminal]
    have byteBound : (n % 128).toNat + 128 < 256 := by omega
    simp [lebBytes, UInt8.toNat_ofNat, Nat.mod_eq_of_lt byteBound] at ih ⊢
    exact ih

theorem unsigned_prefix_preserves_count (count : Nat) :
    decodeUnsigned ((lebBytes (encodeUnsigned count)).map UInt8.toNat) = count := by
  rw [unsigned_bytes_recover, decodeUnsigned_encodeUnsigned]

theorem signed_immediate_preserves_offset (offset : Int) :
    decodeSigned ((lebBytes (encodeSigned offset)).map UInt8.toNat) = offset := by
  rw [signed_bytes_recover, decodeSigned_encodeSigned]

end ParserProofs.WasmCodeDataSections

namespace ParserProofs.WasmModuleSections

open ParserProofs.LEB128 (encodeUnsigned)

structure Export where
  name : List Nat
  kind : Nat
  index : Nat
  deriving DecidableEq

def encodeName (name : List Nat) : List Nat :=
  encodeUnsigned name.length ++ name

def encodeExport (entry : Export) : List Nat :=
  encodeName entry.name ++ [entry.kind] ++ encodeUnsigned entry.index

def exportEntries (entries : List Export) (memoryName : Option (List Nat)) : List Export :=
  entries ++ (memoryName.map (fun name => (⟨name, 2, 0⟩ : Export))).toList

def encodeVector (encode : α → List Nat) (values : List α) : List Nat :=
  encodeUnsigned values.length ++ values.flatMap encode

def encodeExports (entries : List Export) (memoryName : Option (List Nat)) : List Nat :=
  encodeVector encodeExport (exportEntries entries memoryName)

def tableZeroOffset : List Nat := [0x41, 0x00, 0x0B]

def encodeElements (indices : List Nat) : Option (List Nat) :=
  if indices.isEmpty then none
  else some ([1, 0] ++ tableZeroOffset ++ encodeVector encodeUnsigned indices)

private def readUnsigned : List Nat → Option (Nat × List Nat)
  | [] => none
  | byte :: rest =>
    if byte < 128 then some (byte, rest)
    else (readUnsigned rest).map fun (value, tail) => (byte % 128 + 128 * value, tail)

private theorem readUnsigned_append (value : Nat) (tail : List Nat) :
    readUnsigned (encodeUnsigned value ++ tail) = some (value, tail) := by
  induction value using encodeUnsigned.induct with
  | case1 value copy small =>
    change value < 128 at small
    rw [encodeUnsigned.eq_1, ite_eq_left small]
    simp [readUnsigned, small]
  | case2 value copy large ih =>
    change ¬value < 128 at large
    change readUnsigned (encodeUnsigned (value / 128) ++ tail) = some (value / 128, tail) at ih
    rw [encodeUnsigned.eq_1, ite_eq_right large]
    have more : ¬value % 128 + 128 < 128 := by omega
    simp [readUnsigned, more, ih, Nat.mod_add_div]

private def readName (bytes : List Nat) : Option (List Nat × List Nat) := do
  let (length, rest) ← readUnsigned bytes
  return (rest.take length, rest.drop length)

private theorem readName_append (name tail : List Nat) :
    readName (encodeName name ++ tail) = some (name, tail) := by
  simp [readName, encodeName, List.append_assoc, readUnsigned_append]

private def readExport (bytes : List Nat) : Option (Export × List Nat) := do
  let (name, kind :: rest) ← readName bytes | none
  let (index, tail) ← readUnsigned rest
  return (⟨name, kind, index⟩, tail)

private theorem readExport_append (entry : Export) (tail : List Nat) :
    readExport (encodeExport entry ++ tail) = some (entry, tail) := by
  cases entry
  simp [readExport, encodeExport, List.append_assoc, readName_append, readUnsigned_append]

private def readItems (read : List Nat → Option (α × List Nat)) :
    Nat → List Nat → Option (List α × List Nat)
  | 0, bytes => some ([], bytes)
  | count + 1, bytes => do
    let (value, rest) ← read bytes
    let (values, tail) ← readItems read count rest
    return (value :: values, tail)

private theorem readItems_append (encode : α → List Nat) (read : List Nat → Option (α × List Nat))
    (roundtrip : ∀ value tail, read (encode value ++ tail) = some (value, tail))
    (values : List α) (tail : List Nat) :
    readItems read values.length (values.flatMap encode ++ tail) = some (values, tail) := by
  induction values with
  | nil => rfl
  | cons value rest ih => simp [readItems, List.flatMap_cons, List.append_assoc, roundtrip, ih]

private def readVector (read : List Nat → Option (α × List Nat))
    (bytes : List Nat) : Option (Nat × List α × List Nat) := do
  let (count, rest) ← readUnsigned bytes
  let (values, tail) ← readItems read count rest
  return (count, values, tail)

private theorem readVector_encode (encode : α → List Nat) (read : List Nat → Option (α × List Nat))
    (roundtrip : ∀ value tail, read (encode value ++ tail) = some (value, tail))
    (values : List α) :
    readVector read (encodeVector encode values) = some (values.length, values, []) := by
  have items := readItems_append encode read roundtrip values []
  rw [List.append_nil] at items
  simp [readVector, encodeVector, readUnsigned_append, items]

theorem exports_without_memory (entries : List Export) :
    readVector readExport (encodeExports entries none) = some (entries.length, entries, []) := by
  simpa [encodeExports, exportEntries] using readVector_encode encodeExport readExport readExport_append entries

theorem exports_with_memory (entries : List Export) (memoryName : List Nat) :
    readVector readExport (encodeExports entries (some memoryName)) =
      some (entries.length + 1, entries ++ [⟨memoryName, 2, 0⟩], []) := by
  have result := readVector_encode encodeExport readExport readExport_append
    (entries ++ [⟨memoryName, 2, 0⟩])
  rw [List.length_append] at result
  simpa [encodeExports, exportEntries] using result

private def readElements (bytes : List Nat) : Option (Nat × List Nat × List Nat) :=
  match bytes with
  | 1 :: 0 :: 0x41 :: 0x00 :: 0x0B :: rest => readVector readUnsigned rest
  | _ => none

theorem elements_empty : encodeElements [] = none := rfl

theorem elements_nonempty (index : Nat) (rest : List Nat) :
    (encodeElements (index :: rest)).bind readElements =
      some (rest.length + 1, index :: rest, []) := by
  simpa [encodeElements, tableZeroOffset, readElements] using
    readVector_encode encodeUnsigned readUnsigned readUnsigned_append (index :: rest)

end ParserProofs.WasmModuleSections

namespace ParserProofs.WasmStorageSections

open ParserProofs.LEB128

structure Global where
  isMutable : Bool
  initialValue : Int

private def minimumOnly (minimum : Nat) : List Nat :=
  0x00 :: encodeUnsigned minimum

def tablePayload (functionCount : Nat) : List Nat :=
  0x01 :: 0x70 :: minimumOnly (max functionCount 1)

def memoryPayload (minPages : Nat) : List Nat :=
  0x01 :: minimumOnly minPages

def globalEntry (global : Global) : List Nat :=
  [0x7e, if global.isMutable then 0x01 else 0x00, 0x42] ++
    encodeSigned global.initialValue ++ [0x0b]

private def frame (id : Nat) (payload : List Nat) : List Nat :=
  id :: (encodeUnsigned payload.length ++ payload)

def encode (functionCount minPages : Nat) (globals : List Global) : List Nat :=
  frame 4 (tablePayload functionCount) ++ frame 5 (memoryPayload minPages) ++
    match globals with
    | [] => []
    | _ :: _ => frame 6 (encodeUnsigned globals.length ++ globals.flatMap globalEntry)

theorem table_minimum_only (functionCount : Nat) :
    ∃ limit, tablePayload functionCount = [0x01, 0x70, 0x00] ++ limit ∧
      CanonicalUnsigned limit ∧ decodeUnsigned limit = max functionCount 1 :=
  ⟨encodeUnsigned (max functionCount 1), rfl, encodeUnsigned_canonical _,
    decodeUnsigned_encodeUnsigned _⟩

theorem memory_preserves_pages (minPages : Nat) :
    ∃ limit, memoryPayload minPages = [0x01, 0x00] ++ limit ∧
      CanonicalUnsigned limit ∧ decodeUnsigned limit = minPages :=
  ⟨encodeUnsigned minPages, rfl, encodeUnsigned_canonical _, decodeUnsigned_encodeUnsigned _⟩

theorem global_preserves_mutability_and_initializer (global : Global) :
    ∃ immediate,
      globalEntry global = [0x7e, global.isMutable.toNat, 0x42] ++ immediate ++ [0x0b] ∧
      CanonicalSigned immediate ∧ decodeSigned immediate = global.initialValue := by
  refine ⟨encodeSigned global.initialValue, ?_, encodeSigned_canonical _,
    decodeSigned_encodeSigned _⟩
  cases global with
  | mk isMutable initialValue => cases isMutable <;> rfl

end ParserProofs.WasmStorageSections

namespace ParserProofs.WasmStaticDataLayout

def dataOffsetLimit : Nat := 2^31 - 1
def pageSize : Nat := 65536
def maxMemoryPages : Nat := 65536
def initialHeapPages : Nat := 16
def heapAlignment : Nat := 16

-- The last aligned address for which the legacy initial page count fits wasm32.
def heapBaseLimit : Nat :=
  (maxMemoryPages - initialHeapPages + 1) * pageSize - heapAlignment

structure Placement where
  offset : Nat
  nextCursor : Nat
  deriving DecidableEq

structure HeapLayout where
  base : Nat
  pages : Nat
  deriving DecidableEq

def place (cursor length : Nat) : Option Placement :=
  if cursor ≤ dataOffsetLimit ∧ cursor + length ≤ heapBaseLimit then
    some ⟨cursor, cursor + length⟩
  else none

def alignHeap (cursor : Nat) : Nat :=
  (cursor + (heapAlignment - 1)) / heapAlignment * heapAlignment

def initialPages (base : Nat) : Nat :=
  base / pageSize + initialHeapPages

def finish (cursor : Nat) : Option HeapLayout :=
  if cursor ≤ heapBaseLimit then
    let base := alignHeap cursor
    some ⟨base, initialPages base⟩
  else none

theorem place_spec (cursor length : Nat) (plan : Placement) :
    place cursor length = some plan ↔
      plan.offset = cursor ∧ plan.nextCursor = plan.offset + length ∧
      plan.offset ≤ dataOffsetLimit ∧ plan.nextCursor ≤ heapBaseLimit := by
  unfold place
  split
  · rename_i fits
    constructor
    · intro h
      cases h
      exact ⟨rfl, rfl, fits.1, fits.2⟩
    · rintro ⟨hOffset, hEnd, _, _⟩
      cases plan
      simp_all
  · rename_i tooLarge
    simp only [reduceCtorEq, false_iff]
    rintro ⟨offset, next, offsetFits, endFits⟩
    rw [offset] at offsetFits
    rw [next, offset] at endFits
    exact tooLarge ⟨offsetFits, endFits⟩

theorem place_rejects_iff (cursor length : Nat) :
    place cursor length = none ↔
      dataOffsetLimit < cursor ∨ heapBaseLimit < cursor + length := by
  simp [place]
  omega

theorem consecutive_segments_disjoint {cursor firstLength secondLength : Nat}
    {first second : Placement}
    (hFirst : place cursor firstLength = some first)
    (hSecond : place first.nextCursor secondLength = some second) :
    cursor ≤ first.offset ∧ first.offset ≤ first.nextCursor ∧
      first.nextCursor ≤ second.offset ∧ second.offset ≤ second.nextCursor := by
  obtain ⟨_, _, _, _⟩ := (place_spec _ _ _).mp hFirst
  obtain ⟨_, _, _, _⟩ := (place_spec _ _ _).mp hSecond
  omega

theorem alignHeap_spec (cursor : Nat) :
    cursor ≤ alignHeap cursor ∧ alignHeap cursor % heapAlignment = 0 ∧
      alignHeap cursor < cursor + heapAlignment := by
  unfold alignHeap heapAlignment
  omega

theorem finish_spec {cursor : Nat} {plan : HeapLayout}
    (h : finish cursor = some plan) :
    cursor ≤ plan.base ∧ plan.base % heapAlignment = 0 ∧
      plan.base < cursor + heapAlignment ∧
      plan.base ≤ heapBaseLimit ∧ plan.pages = initialPages plan.base ∧
      plan.pages ≤ maxMemoryPages ∧ plan.base < plan.pages * pageSize := by
  unfold finish at h
  split at h
  · rename_i fits
    cases h
    obtain ⟨ordered, aligned, nearest⟩ := alignHeap_spec cursor
    refine ⟨ordered, aligned, nearest, ?_, rfl, ?_, ?_⟩ <;>
      simp only [heapBaseLimit, initialPages, heapAlignment, maxMemoryPages, pageSize,
        initialHeapPages] at * <;> omega
  · contradiction

theorem finish_rejects_iff (cursor : Nat) :
    finish cursor = none ↔ maxMemoryPages < initialPages (alignHeap cursor) := by
  unfold finish initialPages alignHeap heapBaseLimit maxMemoryPages initialHeapPages
    pageSize heapAlignment
  have h : (cursor + (16 - 1)) / 16 * 16 / 65536 = (cursor + 15) / 65536 := by
    rw [show (16 - 1 : Nat) = 15 by rfl, Nat.mul_comm,
      show (65536 : Nat) = 16 * 4096 by rfl,
      Nat.mul_div_mul_left _ _ (by decide), Nat.div_div_eq_div_mul]
  rw [h]
  split <;> simp <;> omega

theorem placement_fits_words {cursor length : Nat} {plan : Placement}
    (h : place cursor length = some plan) :
    plan.offset < 2^31 ∧ plan.nextCursor < 2^32 - 1 := by
  obtain ⟨_, _, _, _⟩ := (place_spec _ _ _).mp h
  simp only [dataOffsetLimit, heapBaseLimit, maxMemoryPages, initialHeapPages,
    pageSize, heapAlignment] at *
  omega

theorem heap_layout_fits_words {cursor : Nat} {plan : HeapLayout}
    (h : finish cursor = some plan) :
    plan.base < 2^32 ∧ plan.pages < 2^32 - 1 := by
  obtain ⟨_, _, _, _, _, _, _⟩ := finish_spec h
  simp only [heapBaseLimit, maxMemoryPages, initialHeapPages, pageSize, heapAlignment] at *
  omega

end ParserProofs.WasmStaticDataLayout

namespace ParserProofs.WasmTypeImportFunction

open LEB128 (encodeUnsigned)

structure FunctionType where
  params : List Nat
  results : List Nat

structure FunctionImport where
  moduleName : List Nat
  fieldName : List Nat
  typeIndex : Nat

def encodeVector (encode : α → List Nat) (items : List α) : List Nat :=
  encodeUnsigned items.length ++ items.flatMap encode

def encodeBytes : List Nat → List Nat := encodeVector fun byte => [byte]

def encodeType (type : FunctionType) : List Nat :=
  0x60 :: (encodeBytes type.params ++ encodeBytes type.results)

def encodeImport (entry : FunctionImport) : List Nat :=
  encodeBytes entry.moduleName ++ encodeBytes entry.fieldName ++ [0] ++ encodeUnsigned entry.typeIndex

def encodeTypes : List FunctionType → List Nat := encodeVector encodeType

def encodeImports : List FunctionImport → List Nat := encodeVector encodeImport

def encodeFunctions : List Nat → List Nat := encodeVector encodeUnsigned

/-- Custom "name" section payload. Function indices include imports, and
    each name is a sequence of UTF-8 bytes, not Unicode scalar values. -/
def encodeFunctionNames (names : List (List Nat)) : List Nat :=
  let entries := encodeVector (fun (name, index) => encodeUnsigned index ++ encodeBytes name)
    names.zipIdx
  encodeBytes [0x6E, 0x61, 0x6D, 0x65] ++ [1] ++ encodeBytes entries

private def readUnsigned : List Nat → Option (Nat × List Nat)
  | [] => none
  | byte :: bytes => do
    if byte < 128 then
      some (byte, bytes)
    else
      let (rest, tail) ← readUnsigned bytes
      some (byte % 128 + 128 * rest, tail)

private theorem readUnsigned_append (value : Nat) (tail : List Nat) :
    readUnsigned (encodeUnsigned value ++ tail) = some (value, tail) := by
  induction value using LEB128.encodeUnsigned.induct with
  | case1 n copy small =>
    change n < 128 at small
    rw [LEB128.encodeUnsigned.eq_1, ite_eq_left small]
    simp [readUnsigned, small]
  | case2 n copy large ih =>
    change ¬ n < 128 at large
    change readUnsigned (encodeUnsigned (n / 128) ++ tail) = some (n / 128, tail) at ih
    rw [LEB128.encodeUnsigned.eq_1, ite_eq_right large]
    simp [readUnsigned, show ¬ n % 128 + 128 < 128 by omega, ih]
    omega

private def readItems (read : List Nat → Option (α × List Nat)) :
    Nat → List Nat → Option (List α × List Nat)
  | 0, bytes => some ([], bytes)
  | count + 1, bytes => do
    let (item, next) ← read bytes
    let (items, tail) ← readItems read count next
    some (item :: items, tail)

private def readVector (read : List Nat → Option (α × List Nat))
    (bytes : List Nat) : Option (List α × List Nat) := do
  let (count, rest) ← readUnsigned bytes
  readItems read count rest

private theorem readItems_append (encode : α → List Nat)
    (read : List Nat → Option (α × List Nat))
    (step : ∀ item tail, read (encode item ++ tail) = some (item, tail))
    (items : List α) (tail : List Nat) :
    readItems read items.length (items.flatMap encode ++ tail) = some (items, tail) := by
  induction items with
  | nil => rfl
  | cons head rest ih =>
    simp [readItems, List.append_assoc, step, ih]

private theorem readVector_append (encode : α → List Nat)
    (read : List Nat → Option (α × List Nat))
    (step : ∀ item tail, read (encode item ++ tail) = some (item, tail))
    (items : List α) (tail : List Nat) :
    readVector read (encodeVector encode items ++ tail) = some (items, tail) := by
  simp [readVector, encodeVector, List.append_assoc, readUnsigned_append, readItems_append, step]

private def readByte : List Nat → Option (Nat × List Nat)
  | [] => none
  | byte :: tail => some (byte, tail)

private def readBytes : List Nat → Option (List Nat × List Nat) := readVector readByte

private theorem readBytes_append (bytes tail : List Nat) :
    readBytes (encodeBytes bytes ++ tail) = some (bytes, tail) :=
  readVector_append _ readByte (by intros; rfl) bytes tail

private def readType : List Nat → Option (FunctionType × List Nat)
  | 0x60 :: bytes => do
    let (params, rest) ← readBytes bytes
    let (results, tail) ← readBytes rest
    some (⟨params, results⟩, tail)
  | _ => none

private theorem readType_append (type : FunctionType) (tail : List Nat) :
    readType (encodeType type ++ tail) = some (type, tail) := by
  cases type
  simp [encodeType, readType, List.append_assoc, readBytes_append]

private def readImport (bytes : List Nat) : Option (FunctionImport × List Nat) := do
  let (moduleName, rest) ← readBytes bytes
  let (fieldName, desc) ← readBytes rest
  let 0 :: indexBytes := desc | none
  let (typeIndex, tail) ← readUnsigned indexBytes
  some (⟨moduleName, fieldName, typeIndex⟩, tail)

private theorem readImport_append (entry : FunctionImport) (tail : List Nat) :
    readImport (encodeImport entry ++ tail) = some (entry, tail) := by
  cases entry
  simp [encodeImport, readImport, List.append_assoc, readBytes_append, readUnsigned_append]

theorem types_roundtrip (types : List FunctionType) (tail : List Nat) :
    readVector readType (encodeTypes types ++ tail) = some (types, tail) :=
  readVector_append _ _ readType_append types tail

theorem imports_roundtrip (imports : List FunctionImport) (tail : List Nat) :
    readVector readImport (encodeImports imports ++ tail) = some (imports, tail) :=
  readVector_append _ _ readImport_append imports tail

theorem functions_roundtrip (indices : List Nat) (tail : List Nat) :
    readVector readUnsigned (encodeFunctions indices ++ tail) = some (indices, tail) :=
  readVector_append _ _ readUnsigned_append indices tail

end ParserProofs.WasmTypeImportFunction
