import BackendProofs.WasmSections
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.WasmCodeDataSectionsFFI

open ParserProofs.WasmCodeDataSections

private def readBodies (lengths : Array UInt64) (payload : ByteArray) :
    Option (List (Option ByteArray)) := do
  let mut start := 0
  let mut bodies := []
  for length in lengths do
    if length == 0xFFFFFFFFFFFFFFFF then
      bodies := none :: bodies
    else
      let stop := start + length.toNat
      if stop > payload.size then return ← none
      bodies := some (payload.extract start stop) :: bodies
      start := stop
  if start != payload.size then return ← none
  return bodies.reverse

private def readSegments (words : Array UInt64) (payload : ByteArray) :
    Option (List (Int × ByteArray)) := do
  if words.size % 2 != 0 then return ← none
  let mut start := 0
  let mut segments := []
  for h : i in [:words.size / 2] do
    have pairIndex : i < words.size / 2 := h.upper
    let offset := (words[2 * i]'(by omega)).toInt64.toInt
    let stop := start + (words[2 * i + 1]'(by omega)).toNat
    if stop > payload.size then return ← none
    segments := (offset, payload.extract start stop) :: segments
    start := stop
  if start != payload.size then return ← none
  return segments.reverse

-- Code words contain one length per function (UINT64_MAX denotes a missing body).
-- Data words contain pairs of signed offset bits and byte length. Payloads are packed in order.
@[export kswiftk_lean_wasm_code_data_encode]
def encode (sectionID : UInt8) (words : Array UInt64) (payload : ByteArray) : Option ByteArray :=
  match sectionID with
  | 10 => (readBodies words payload).map encodeCode
  | 11 => (readSegments words payload).map fun segments => (encodeData segments).getD ByteArray.empty
  | _ => none

end ParserProofs.Runtime.WasmCodeDataSectionsFFI

namespace ParserProofs.Runtime.WasmModuleSectionsFFI

open ParserProofs.WasmModuleSections

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def readWords (read : Nat → UInt64) (start stop : Nat) : List Nat := Id.run do
  let mut reversed := []
  for i in [start:stop] do
    reversed := (read i).toNat :: reversed
  return reversed.reverse

/-- Input: export count, optional memory name length, table count, each
    length-prefixed export with kind and index, memory bytes and table indices.
    Output: export length, export bytes, element bytes. -/
private def plan (read : Nat → UInt64) (inputEnd : Nat) : Except String (Array UInt64) := do
  let invalidInput := "Invalid Wasm module sections word plan"
  if inputEnd < 3 then throw invalidInput
  let exportCount := (read 0).toNat
  let memoryLength := read 1
  let memoryPresent := memoryLength != 0xFFFFFFFFFFFFFFFF
  let memoryCount := if memoryPresent then memoryLength.toNat else 0
  let tableCount := (read 2).toNat
  if 3 + exportCount * 3 + memoryCount + tableCount > inputEnd then throw invalidInput
  let tableStart := inputEnd - tableCount
  let memoryStart := tableStart - memoryCount
  let mut cursor := 3
  let mut reversedExports := []
  for _ in [:exportCount] do
    if cursor >= memoryStart then throw invalidInput
    let nameEnd := cursor + 1 + (read cursor).toNat
    if nameEnd + 2 > memoryStart then throw invalidInput
    let name := readWords read (cursor + 1) nameEnd
    reversedExports := ⟨name, (read nameEnd).toNat, (read (nameEnd + 1)).toNat⟩ :: reversedExports
    cursor := nameEnd + 2
  if cursor != memoryStart then throw invalidInput
  let memoryName := if memoryPresent then some (readWords read memoryStart tableStart) else none
  let exportBytes := encodeExports reversedExports.reverse memoryName
  let elementBytes := (encodeElements (readWords read tableStart inputEnd)).getD []
  return (UInt64.ofNat exportBytes.length ::
    (exportBytes ++ elementBytes).map (fun byte => UInt64.ofNat byte)).toArray

-- Compatibility ABI shares the same plan as the generated typed route.
@[export kswiftk_lean_wasm_module_sections_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let words ← match plan (fun i => readInput context i.toUInt64) inputCount.toNat with
    | .error message => throw (IO.userError message)
    | .ok words => pure words
  for i in [:words.size] do
    writeOutput context i.toUInt64 (words[i]?.getD 0)
  return words.size.toUInt64

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

-- @describe word ParserProofs.Runtime.WasmModuleSectionsFFI.run
def run (input : Input) : Result :=
  match plan (fun i => input.words[i]?.getD 0xFFFFFFFFFFFFFFFF) input.words.size with
  | .error _ => ⟨false, #[]⟩
  | .ok words => ⟨true, words⟩

end ParserProofs.Runtime.WasmModuleSectionsFFI

namespace ParserProofs.Runtime.WasmStorageSectionsFFI

open ParserProofs.WasmStorageSections

/- Input words: table function count, memory minimum pages, then (mutable, i64 bits) pairs. -/
@[export kswiftk_lean_wasm_storage_sections_compute]
def compute (context inputCount : USize) : IO Unit := do
  let wordCount := inputCount.toNat
  if wordCount < 2 || wordCount % 2 != 0 then
    throw (IO.userError "Invalid Wasm storage sections input length")
  let functionCount := (← LeanBatch.read context 0).toNat
  let minPages := (← LeanBatch.read context 1).toNat
  let mut globals : List Global := []
  for index in [1:wordCount / 2] do
    let flag ← LeanBatch.read context (2 * index).toUSize
    if flag > 1 then
      throw (IO.userError "Invalid Wasm global mutability")
    let bits ← LeanBatch.read context (2 * index + 1).toUSize
    globals := ⟨flag == 1, bits.toInt64.toInt⟩ :: globals
  for byte in encode functionCount minPages globals.reverse do
    LeanBatch.append context (UInt64.ofNat byte)

end ParserProofs.Runtime.WasmStorageSectionsFFI

namespace ParserProofs.Runtime.WasmStaticDataLayoutFFI

open ParserProofs.WasmStaticDataLayout

-- Lower word: offset or heap base. Upper word: next cursor or initial pages.
def pack (lower upper : Nat) : UInt64 :=
  UInt64.ofNat (upper * 2^32 + lower)

def rejected : UInt64 := 0xFFFFFFFFFFFFFFFF

theorem pack_spec {lower upper : Nat} (lowFits : lower < 2^32) (highFits : upper < 2^32 - 1) :
    (pack lower upper).toNat % 2^32 = lower ∧
      (pack lower upper).toNat / 2^32 = upper ∧ pack lower upper ≠ rejected := by
  have hPacked : (pack lower upper).toNat = upper * 2^32 + lower :=
    UInt64.toNat_ofNat_of_lt' (by change upper * 2^32 + lower < 2^64; omega)
  refine ⟨?_, ?_, ?_⟩
  · rw [hPacked]
    omega
  · rw [hPacked]
    omega
  · intro h
    have equal := congrArg UInt64.toNat h
    rw [hPacked] at equal
    change _ = 2^64 - 1 at equal
    omega

@[export kswiftk_lean_wasm_static_data_place]
def placeFrom (cursor length : UInt64) : UInt64 :=
  match place cursor.toNat length.toNat with
  | some plan => pack plan.offset plan.nextCursor
  | none => rejected

theorem placeFrom_spec (cursor length : UInt64) :
    match place cursor.toNat length.toNat with
    | some plan =>
      (placeFrom cursor length).toNat % 2^32 = plan.offset ∧
        (placeFrom cursor length).toNat / 2^32 = plan.nextCursor ∧
        placeFrom cursor length ≠ rejected
    | none => placeFrom cursor length = rejected := by
  cases h : place cursor.toNat length.toNat with
  | some plan =>
    obtain ⟨offsetFits, nextCursorFits⟩ := placement_fits_words h
    have offsetWordFits : plan.offset < 2^32 := by omega
    rw [placeFrom, h]
    exact pack_spec offsetWordFits nextCursorFits
  | none => simp [placeFrom, h]

@[export kswiftk_lean_wasm_static_data_finish]
def finishFrom (cursor : UInt64) : UInt64 :=
  match finish cursor.toNat with
  | some plan => pack plan.base plan.pages
  | none => rejected

theorem finishFrom_spec (cursor : UInt64) :
    match finish cursor.toNat with
    | some plan =>
      (finishFrom cursor).toNat % 2^32 = plan.base ∧
        (finishFrom cursor).toNat / 2^32 = plan.pages ∧
        finishFrom cursor ≠ rejected
    | none => finishFrom cursor = rejected := by
  cases h : finish cursor.toNat with
  | some plan =>
    obtain ⟨baseFits, pagesFit⟩ := heap_layout_fits_words h
    rw [finishFrom, h]
    exact pack_spec baseFits pagesFit
  | none => simp [finishFrom, h]

end ParserProofs.Runtime.WasmStaticDataLayoutFFI

namespace ParserProofs.Runtime.WasmTypeImportFunctionScan

open ParserProofs.WasmTypeImportFunction

structure Input where
  words : Array UInt64
  sectionID : UInt8

structure Result where
  valid : UInt8
  bytes : Array UInt64

private def readWord : List Nat → Option (Nat × List Nat)
  | [] => none
  | word :: rest => some (word, rest)

private def readBlob (words : List Nat) : Option (List Nat × List Nat) := do
  let (size, rest) ← readWord words
  let (bytes, tail) := rest.splitAt size
  if bytes.length == size && bytes.all (· < 256) then some (bytes, tail) else none

private def readType (words : List Nat) : Option (FunctionType × List Nat) := do
  let (params, rest) ← readBlob words
  let (results, tail) ← readBlob rest
  some (⟨params, results⟩, tail)

private def readImport (words : List Nat) : Option (FunctionImport × List Nat) := do
  let (moduleName, rest) ← readBlob words
  let (fieldName, indexWords) ← readBlob rest
  let (index, tail) ← readWord indexWords
  some (⟨moduleName, fieldName, index⟩, tail)

private def readRows (read : List Nat → Option (α × List Nat)) (words : List Nat) :
    Option (List α) := do
  let (count, tail) ← readWord words
  let mut remaining := tail
  let mut rows := []
  for _ in [:count] do
    let (row, rest) ← read remaining
    rows := row :: rows
    remaining := rest
  if remaining.isEmpty then some rows.reverse else none

-- @describe word ParserProofs.Runtime.WasmTypeImportFunctionScan.run
def run (input : Input) : Result :=
  let words := input.words.toList.map UInt64.toNat
  let encoded := match input.sectionID with
    | 0 => (readRows readBlob words).map encodeFunctionNames
    | 1 => (readRows readType words).map encodeTypes
    | 2 => (readRows readImport words).map encodeImports
    | 3 => some (encodeFunctions words)
    | _ => none
  match encoded with
  | some bytes => ⟨1, (bytes.map UInt64.ofNat).toArray⟩
  | none => ⟨0, #[]⟩

end ParserProofs.Runtime.WasmTypeImportFunctionScan
