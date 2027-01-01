import ParserProofs.JVMClassfile
import BackendProofs.JVMConstantToReified
import ParserProofs.Runtime.DescriptionTransport

set_option warningAsError true

namespace ParserProofs.Runtime.JVMClassCursor

open ParserProofs.JVMClassCursor

structure Input where
  size : UInt64
  offset : UInt64
  width : UInt8
  distance : UInt64
  b0 : UInt8
  b1 : UInt8
  b2 : UInt8
  b3 : UInt8

structure Result where
  valid : Bool
  value : UInt64
  next : UInt64

private def byteAt (input : Input) (index : Nat) : UInt8 :=
  match index - input.offset.toNat with
  | 0 => input.b0
  | 1 => input.b1
  | 2 => input.b2
  | _ => input.b3

-- @describe word ParserProofs.Runtime.JVMClassCursor.run
def run (input : Input) : Result :=
  let size := input.size.toNat
  let offset := input.offset.toNat
  let readWidth (width : Width) := read width size (byteAt input) offset
  let (value, next) := match input.width with
    | 0 => skip size offset input.distance.toInt64.toInt
    | 1 => readWidth .u1
    | 2 => readWidth .u2
    | 4 => readWidth .u4
    | _ => (none, offset)
  match value with
  | some word => ⟨true, word.toUInt64, next.toUInt64⟩
  | none => ⟨false, 4294967296, next.toUInt64⟩

end ParserProofs.Runtime.JVMClassCursor

namespace ParserProofs.Runtime.JVMClassfileScalar

open ParserProofs.JVMClassfileScalar

structure Input where
  width : UInt64
  value : UInt64

structure Result where
  count : UInt64
  b0 : UInt64
  b1 : UInt64
  b2 : UInt64
  b3 : UInt64

-- @describe word ParserProofs.Runtime.JVMClassfileScalar.run
def run (input : Input) : Result :=
  let value := input.value.toNat
  if input.width = 2 then
    if h : value < 65536 then
      let (b0, b1) := u2 ⟨value, h⟩
      ⟨2, b0.val.toUInt64, b1.val.toUInt64, 0, 0⟩
    else ⟨0, 0, 0, 0, 0⟩
  else if input.width = 4 then
    if h : value < 4294967296 then
      let (b0, b1, b2, b3) := u4 ⟨value, h⟩
      ⟨4, b0.val.toUInt64, b1.val.toUInt64, b2.val.toUInt64, b3.val.toUInt64⟩
    else ⟨0, 0, 0, 0, 0⟩
  else ⟨0, 0, 0, 0, 0⟩

theorem run_accepts_exactly (input : Input) :
    (run input).count ≠ 0 ↔
      (input.width = 2 ∧ input.value.toNat < 65536) ∨
      (input.width = 4 ∧ input.value.toNat < 4294967296) := by
  by_cases h2 : input.width = 2 <;> by_cases h4 : input.width = 4
  · have : (2 : UInt64) = 4 := h2.symm.trans h4
    contradiction
  · by_cases hv : input.value.toNat < 65536 <;> simp [run, h2, hv]
  · by_cases hv : input.value.toNat < 4294967296 <;> simp [run, h4, hv]
  · simp [run, h2, h4]

end ParserProofs.Runtime.JVMClassfileScalar

namespace ParserProofs.Runtime.JVMConstantPoolSeeding

open ParserProofs.JVMConstantPoolSeeding

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def u64LE (value : Nat) : List UInt8 :=
  ((List.range 8).map fun index => UInt8.ofNat ((value / 256 ^ index) % 256))

def readU64LE (bytes : List UInt8) : Option (Nat × List UInt8) := do
  let (value, next) ← DescriptionTransport.readU64 (bytes.take 8).toByteArray 0
  some (value, bytes.drop next)

private def readEntry (bytes : ByteArray) (pos : Nat) : Option (PoolEntry × Nat) := do
  let (length, start) ← DescriptionTransport.readU64 bytes pos
  let stop := start + length
  if stop ≤ bytes.size then
    some ((bytes.extract start stop).toList, stop)
  else
    none

def parseEntries (count : Nat) (bytes : List UInt8) : Option (List PoolEntry × List UInt8) := do
  if count == 0 then return ([], bytes)
  let (entries, finish) ← DescriptionTransport.readMany (readEntry bytes.toByteArray) count 0
  some (entries, bytes.drop finish)

private def appendEntry (out : ByteArray) (entry : PoolEntry) (indexed : Bool) : ByteArray :=
  let framed := DescriptionTransport.pushU64LE
    (DescriptionTransport.pushU64LE out entry.length) (if indexed then 1 else 0)
  entry.foldl ByteArray.push framed

-- Keep traversal stack-bounded even for a full 65,534-slot JVM pool.
-- Like List.zip, stop at the shorter input without changing the count frame.
private def appendEntriesLoop (out : ByteArray) : List PoolEntry → List Bool → ByteArray
  | entry :: entries, indexed :: flags => appendEntriesLoop (appendEntry out entry indexed) entries flags
  | _, _ => out

private def appendEntries (out : ByteArray) (entries : List PoolEntry) (flags : List Bool) : ByteArray :=
  appendEntriesLoop (DescriptionTransport.pushU64LE out entries.length) entries flags

def encodeEntry : PoolEntry × Bool → List UInt8
  | (entry, indexed) => (appendEntry ByteArray.empty entry indexed).toList

def encodeEntries (entries : List PoolEntry) (flags : List Bool) : List UInt8 :=
  (appendEntries ByteArray.empty entries flags).toList

private def encodePlanBytes : Option (List PoolEntry × List Bool) → ByteArray
  | some (entries, flags) => appendEntries (DescriptionTransport.pushU64LE ByteArray.empty 1) entries flags
  | none => DescriptionTransport.pushU64LE ByteArray.empty 0

def encodePlan (plan : Option (List PoolEntry × List Bool)) : List UInt8 :=
  (encodePlanBytes plan).toList

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packOutput (bytes : List UInt8) : Array UInt64 :=
  DescriptionTransport.packByteArray bytes.toByteArray

-- @describe word ParserProofs.Runtime.JVMConstantPoolSeeding.run
def run (input : ScanInput) : ScanResult :=
  let entries : Option (List PoolEntry) := do
    let (count, next) ← DescriptionTransport.readU64 input.bytes 0
    let (entries, _) ← DescriptionTransport.readMany (readEntry input.bytes) count next
    return entries
  ⟨DescriptionTransport.packByteArray (encodePlanBytes (entries.bind seedPlan))⟩

end ParserProofs.Runtime.JVMConstantPoolSeeding

namespace ParserProofs.Runtime.JVMInstructionLengthScan

structure Input where
  code : Array UInt64
  pc : UInt64
  codeSize : UInt64

structure Result where
  length : UInt64

-- @describe word ParserProofs.Runtime.JVMInstructionLengthScan.run
def run (input : Input) : Result :=
  let pc := input.pc.toNat
  let inst := ParserProofs.JVMReifiedBody.instructionWithLimit input.code pc input.codeSize.toNat
  ⟨((inst.map fun inst => inst.endPC - pc).getD 0).toUInt64⟩

end ParserProofs.Runtime.JVMInstructionLengthScan

namespace ParserProofs.Runtime.JVMMethodInputFFI

open ParserProofs.JVMMethodInput

-- Counts prefix arrays and UTF-8 strings. Options use a presence bit.
abbrev Decoder := ReaderT (Array Nat) (StateT Nat Option)

def word : Decoder Nat := do
  let index ← get
  let input ← read
  let value ← input[index]?
  set (index + 1)
  return value

def bit : Decoder Bool := do
  match ← word with
  | 0 => return false
  | 1 => return true
  | _ => failure

def optional (item : Decoder α) : Decoder (Option α) := do
  if ← bit then return some (← item) else return none

def vector (item : Decoder α) : Decoder (Array α) := do
  let count ← word
  if count > (← read : Array Nat).size - (← get) then failure
  let mut items := Array.mkEmpty count
  for _ in [:count] do
    items := items.push (← item)
  return items

def text : Decoder String := do
  let bytes ← vector do
    let value ← word
    if value > 255 then failure else return value.toUInt8
  String.fromUTF8? ⟨bytes⟩

def value : Decoder Value := do
  return ⟨← word, ← text, ← text⟩

def label : Decoder Nat := do
  let number ← word
  if number > 9223372036854775807 then failure else return number

def instruction : Decoder Instruction := do
  return ⟨← text, ← optional label, ← vector value, ← vector word⟩

def handler : Decoder Handler := do
  return ⟨← label, ← label, ← label, ← optional text⟩

def method : Decoder Method := do
  return ⟨← text, ← text, ← bit, ← bit, ← bit, ← bit, ← vector text, ← text, ← word,
    ← vector value, ← optional value, ← vector instruction, ← vector handler⟩

def encodeVector (encode : α → Array Nat) (items : Array α) : Array Nat := Id.run do
  let mut words := #[items.size]
  for item in items do
    for word in encode item do
      words := words.push word
  return words

def encodeOptional (encode : α → Array Nat) : Option α → Array Nat
  | none => #[0]
  | some item => #[1] ++ encode item

def encodeText (text : String) : Array Nat :=
  #[text.utf8ByteSize] ++ text.toUTF8.data.map UInt8.toNat

def encodeValue (value : Value) : Array Nat :=
  #[value.slot] ++ encodeText value.descriptor ++ encodeText value.refinement

def encodeInstruction (instruction : Instruction) : Array Nat :=
  encodeText instruction.opcode ++ encodeOptional (fun label => #[label]) instruction.label ++
    encodeVector encodeValue instruction.operands ++ #[instruction.payload.size] ++ instruction.payload

def encodeHandler (handler : Handler) : Array Nat :=
  #[handler.start, handler.stop, handler.target] ++ encodeOptional encodeText handler.catchType

def encodeMethod (method : Method) : Array Nat :=
  encodeText method.owner ++ encodeText method.name ++
    #[method.isInstance.toNat, method.isConstructor.toNat, method.isSuspend.toNat, method.isAbstract.toNat] ++
    encodeVector encodeText method.parameters ++ encodeText method.result ++ #[method.parameterCount] ++
    encodeVector encodeValue method.locals ++ encodeOptional encodeValue method.continuation ++
    encodeVector encodeInstruction method.instructions ++ encodeVector encodeHandler method.handlers

def checkedSnapshot (input : Array Nat) : Option (Array Nat × Layout) := do
  let (decoded, endIndex) ← (method.run input).run 0
  if endIndex != input.size then return ← none
  let layout ← validate decoded
  let encoded := encodeMethod decoded
  if encoded = input then some (encoded, layout) else none

theorem accepted_snapshot_round_trips {input encoded : Array Nat} {layout : Layout}
    (accepted : checkedSnapshot input = some (encoded, layout)) : encoded = input := by
  unfold checkedSnapshot at accepted
  cases decoded : (method.run input).run 0 with
  | none => simp [decoded] at accepted
  | some entry =>
    rcases entry with ⟨source, index⟩
    by_cases endOfInput : index = input.size
    · cases valid : validate source with
      | none => simp [decoded, endOfInput, valid] at accepted
      | some checked =>
        by_cases canonical : encodeMethod source = input
        · simp [decoded, endOfInput, valid, canonical] at accepted
          exact accepted.1.symm
        · simp [decoded, endOfInput, valid, canonical] at accepted
    · simp [decoded, endOfInput] at accepted

def roundTrip (input : Array Nat) : Option (Array Nat) := do
  let (encoded, layout) ← checkedSnapshot input
  let mut output := encoded ++ encodeText layout.descriptor ++ #[layout.maxLocals] ++ layout.parameterSlots
  for range in layout.handlers do
    output := output.push range.start |>.push range.stop |>.push range.target
  return output

end ParserProofs.Runtime.JVMMethodInputFFI

namespace ParserProofs.Runtime.JVMModifiedUTF8FFI

open ParserProofs.JVMModifiedUTF8

@[extern "kswiftk_lean_jvm_mutf8_read_byte"]
opaque readByte (input index : USize) : UInt8

@[extern "kswiftk_lean_jvm_mutf8_read_unit"]
opaque readUnit (input index : USize) : UInt16

@[extern "kswiftk_lean_jvm_mutf8_write_byte"]
opaque writeByte (output index : USize) (value : UInt8) : IO Unit

@[extern "kswiftk_lean_jvm_mutf8_write_unit"]
opaque writeUnit (output index : USize) (value : UInt16) : IO Unit

-- Successful calls return the output count. Rejection starts above the u2 range.
private def rejected : UInt64 := UInt64.ofNat (maxByteCount + 1)
private def bridgeFailure : UInt64 := UInt64.ofNat (2^64 - 1)

@[export kswiftk_lean_jvm_mutf8_encode]
def encodeBuffer (input count output capacity : USize) : IO UInt64 := do
  if count.toNat > maxByteCount then
    return rejected
  let mut units := []
  for index in [:count.toNat] do
    units := readUnit input (USize.ofNat (count.toNat - 1 - index)) :: units
  let some bytes := encodeClassfile units | return rejected
  let length := bytes.length
  if length > capacity.toNat then
    return bridgeFailure
  let mut index : USize := 0
  for byte in bytes do
    writeByte output index byte
    index := index + 1
  return UInt64.ofNat length

@[export kswiftk_lean_jvm_mutf8_decode]
def decodeBuffer (input count output capacity : USize) : IO UInt64 := do
  if count.toNat > maxByteCount then
    return bridgeFailure
  let mut bytes := []
  for index in [:count.toNat] do
    bytes := readByte input (USize.ofNat (count.toNat - 1 - index)) :: bytes
  match decode bytes with
  | .error consumed => return rejected + UInt64.ofNat consumed
  | .ok units =>
    let length := units.length
    if length > capacity.toNat then
      return bridgeFailure
    let mut index : USize := 0
    for unit in units do
      writeUnit output index unit
      index := index + 1
    return UInt64.ofNat length

end ParserProofs.Runtime.JVMModifiedUTF8FFI

namespace ParserProofs.Runtime.JVMRawMethodCodeFFI

open ParserProofs.JVMRawMethodCode

@[extern "kswiftk_lean_jvm_raw_read_byte"]
opaque readByte (context : USize) (index : USize) : UInt8

@[extern "kswiftk_lean_jvm_raw_matches_name"]
opaque matchesName (context : USize) (name : UInt16) : Bool

@[extern "kswiftk_lean_jvm_raw_write_word"]
opaque writeWord (context : USize) (index value : USize) : IO Unit

@[extern "kswiftk_lean_jvm_raw_emit_row"]
opaque emitRow (context : USize) (a b c d : USize) : IO Unit

private def byteView (context limit : USize) : Bytes :=
  ⟨limit.toNat, fun index => readByte context index.toUSize⟩

private def writeWords (context : USize) (words : List Nat) : IO Unit := do
  for (word, index) in words.zipIdx do
    writeWord context index.toUSize word.toUSize

private def rangeWords : Option ByteRange → List Nat
  | none => [0, 0]
  | some range => [range.start, range.stop]

-- @describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.methodScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow
@[export kswiftk_lean_jvm_raw_method_scan]
def methodScan (context start limit : USize) : IO UInt64 := do
  let some result := scanMethod (byteView context limit) start.toNat
    (matchesName context ·.toUInt16) | return 0
  writeWords context ([result.access, result.name, result.descriptor, result.stop] ++
    rangeWords result.code)
  for attr in result.latestFirst.reverse do
    emitRow context attr.name.toUSize attr.payload.start.toUSize attr.payload.stop.toUSize 0
  return 1

-- @describe borrowedByteEventScan ParserProofs.Runtime.JVMRawMethodCodeFFI.codeScan ParserProofs.Runtime.JVMRawMethodCodeFFI.readByte ParserProofs.Runtime.JVMRawMethodCodeFFI.matchesName ParserProofs.Runtime.JVMRawMethodCodeFFI.writeWord ParserProofs.Runtime.JVMRawMethodCodeFFI.emitRow
@[export kswiftk_lean_jvm_raw_code_scan]
def codeScan (context start limit : USize) : IO UInt64 := do
  let bytes := byteView context limit
  let some result := scanCode bytes start.toNat (matchesName context ·.toUInt16) | return 0
  let header := result.header
  writeWords context ([header.maxStack, header.maxLocals, header.code.start, header.code.stop] ++
    rangeWords result.stackMap)
  for index in [0:header.exceptionCount] do
    let row := exceptionAt bytes header index
    emitRow context row.startPC.toUSize row.endPC.toUSize row.handlerPC.toUSize row.catchType.toUSize
  return 1

end ParserProofs.Runtime.JVMRawMethodCodeFFI
