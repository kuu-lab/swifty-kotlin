import BackendProofs.WasmSections
import ParserProofs.Runtime.LeanBatch

set_option warningAsError true

namespace ParserProofs.Runtime.WasmCodeDataSectionsFFI

open ParserProofs.WasmCodeDataSections

structure Input where
  words : Array UInt64
  sectionID : UInt8
  payloadCount : UInt64

structure Result where
  valid : Bool
  frames : Array UInt64

private def appendRow (output : Array UInt64) (headerBytes : List UInt8) (payloadLength : Nat) :
    Array UInt64 := Id.run do
  if payloadLength <= 0xffff && headerBytes.length <= 5 then
    let mut packed := UInt64.ofNat payloadLength ||| (UInt64.ofNat headerBytes.length <<< 16)
    let mut shift : UInt64 := 24
    for byte in headerBytes do
      packed := packed ||| (byte.toUInt64 <<< shift)
      shift := shift + 8
    return output.push packed
  let mut words := output.push 0xffffffffffffffff |>.push (UInt64.ofNat payloadLength) |>.push (UInt64.ofNat headerBytes.length)
  for byte in headerBytes do
    words := words.push byte.toUInt64
  return words

-- Compact rows use 16 payload-length bits, 8 prefix-length bits, and up
-- to five inline prefix bytes. UINT64_MAX selects a wide row with separate
-- payload length, prefix length, and byte words.
-- Each row identifies the framing bytes to emit, then how many bytes from
-- the original payload to append. Invalid lengths never consume a slice.
-- @describe word ParserProofs.Runtime.WasmCodeDataSectionsFFI.run
def run (input : Input) : Result := Id.run do
  let words := input.words
  let total := input.payloadCount.toNat
  let mut consumed := 0
  let mut frames := #[]
  match input.sectionID with
  | 10 =>
    frames := appendRow #[] (sectionPrefix words.size) 0
    for length in words do
      if length == 0xffffffffffffffff then
        frames := appendRow frames (bodyPrefix none) 0
      else
        consumed := consumed + length.toNat
        if consumed > total then return ⟨false, #[]⟩
        frames := appendRow frames (bodyPrefix (some length.toNat)) length.toNat
  | 11 =>
    if words.size % 2 != 0 then return ⟨false, #[]⟩
    if !words.isEmpty then
      frames := appendRow #[] (sectionPrefix (words.size / 2)) 0
      for i in [:words.size / 2] do
        let offset := words[2 * i]!.toInt64.toInt
        let length := words[2 * i + 1]!.toNat
        consumed := consumed + length
        if consumed > total then return ⟨false, #[]⟩
        frames := appendRow frames (segmentPrefix offset length) length
  | _ => return ⟨false, #[]⟩
  if consumed != total then return ⟨false, #[]⟩
  return ⟨true, frames⟩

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

namespace ParserProofs.Runtime.WasmStorageSections

open ParserProofs.WasmStorageSections

structure Input where
  words : Array UInt64

structure Result where
  valid : Bool
  words : Array UInt64

/- Input words: table function count, memory minimum pages, then (mutable, i64 bits) pairs. -/
-- @describe word ParserProofs.Runtime.WasmStorageSections.run
def run (input : Input) : Result := Id.run do
  let wordCount := input.words.size
  if wordCount < 2 || wordCount % 2 != 0 then return ⟨false, #[]⟩
  let functionCount := input.words[0]!.toNat
  let minPages := input.words[1]!.toNat
  let mut globals : List Global := []
  for index in [1:wordCount / 2] do
    let flag := input.words[2 * index]!
    if flag > 1 then return ⟨false, #[]⟩
    let bits := input.words[2 * index + 1]!
    globals := ⟨flag == 1, bits.toInt64.toInt⟩ :: globals
  return ⟨true, (encode functionCount minPages globals.reverse).toArray.map UInt64.ofNat⟩

end ParserProofs.Runtime.WasmStorageSections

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

namespace ParserProofs.Runtime.WasmStaticDataPlacement

structure Input where
  cursor : UInt64
  length : UInt64

structure Result where
  packed : UInt64

-- @describe word ParserProofs.Runtime.WasmStaticDataPlacement.run
def run (input : Input) : Result :=
  ⟨WasmStaticDataLayoutFFI.placeFrom input.cursor input.length⟩

end ParserProofs.Runtime.WasmStaticDataPlacement

namespace ParserProofs.Runtime.WasmStaticDataFinish

structure Input where
  cursor : UInt64

structure Result where
  packed : UInt64

-- @describe word ParserProofs.Runtime.WasmStaticDataFinish.run
def run (input : Input) : Result :=
  ⟨WasmStaticDataLayoutFFI.finishFrom input.cursor⟩

end ParserProofs.Runtime.WasmStaticDataFinish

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
