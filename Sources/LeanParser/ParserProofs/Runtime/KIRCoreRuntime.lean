import ParserProofs.KIRCore
import Std.Data.HashSet.Basic
import ParserProofs.Runtime.FrontendControlFlowRuntime

set_option warningAsError true

section

set_option warningAsError true

namespace ParserProofs.Runtime.InterpreterGraph

open ParserProofs.InterpreterGraph

structure ScanInput where
  bytes : ByteArray
  functionCount : UInt64
  entryIndex : UInt64

structure ScanResult where
  words : Array UInt64

private structure FastFunc where
  isSuspend : Bool
  instructions : Array Inst

private def parseFuncsFast (bytes : ByteArray) (functionCount : Nat) : Array FastFunc := Id.run do
  let total := bytes.size
  let mut pos : Nat := 0
  let mut funcs : Array FastFunc := Array.mkEmpty functionCount
  for _ in [0:functionCount] do
    if pos + 3 > total then
      break
    let flags := bytes.get! pos
    let countLo := bytes.get! (pos + 1)
    let countHi := bytes.get! (pos + 2)
    pos := pos + 3
    let instCount := countLo.toNat + countHi.toNat * 256
    let mut insts : Array Inst := Array.mkEmpty instCount
    for _ in [0:instCount] do
      if pos + 7 > total then
        break
      let action := (bytes.get! pos).toNat
      let target := (bytes.get! (pos + 1)).toNat + (bytes.get! (pos + 2)).toNat * 256
      let aux :=
        (bytes.get! (pos + 3)).toNat +
        (bytes.get! (pos + 4)).toNat * 256 +
        (bytes.get! (pos + 5)).toNat * 65536 +
        (bytes.get! (pos + 6)).toNat * 16777216
      pos := pos + 7
      insts := insts.push ⟨action, target, aux⟩
    funcs := funcs.push ⟨(flags.toNat % 2) == 1, insts⟩
  return funcs

private def analyzeFast (funcs : Array FastFunc) (entryIndex : Nat) : GraphResult := Id.run do
  let mut worklist : Array Nat := #[entryIndex]
  let mut visited : Std.HashSet Nat := ({} : Std.HashSet Nat).insert entryIndex
  for _ in [0:funcs.size + 1] do
    if worklist.isEmpty then
      return success
    let functionIndex := worklist.back!
    worklist := worklist.pop
    if h : functionIndex < funcs.size then
      let func := funcs[functionIndex]
      if func.isSuspend then
        return failure functionIndex 65535 6 0
      let mut instIdx : Nat := 0
      for inst in func.instructions do
        if inst.action == 0 then
          pure ()
        else if inst.action == 7 then
          let target := inst.target - 1
          if !visited.contains target then
            visited := visited.insert target
            worklist := worklist.push target
        else
          return failure functionIndex instIdx inst.action inst.aux
        instIdx := instIdx + 1
  return success

-- @describe word ParserProofs.Runtime.InterpreterGraph.run
def run (input : ScanInput) : ScanResult :=
  let funcs := parseFuncsFast input.bytes input.functionCount.toNat
  let result := analyzeFast funcs input.entryIndex.toNat
  ⟨#[
    UInt64.ofNat result.status,
    UInt64.ofNat result.functionIndex,
    UInt64.ofNat result.instructionIndex,
    UInt64.ofNat result.reasonCode,
    UInt64.ofNat result.aux
  ]⟩

end ParserProofs.Runtime.InterpreterGraph

end

section
/-
Record-shaped KIR label relocation for the generated word binding.
Input: rows of (kind, target bits) pairs, the presence flag for the existing
stream's maximum label id, and that maximum's bit pattern. Output: validity
flag then one rewritten target bit pattern per input row, in order.
-/

open ParserProofs.KIRLabelRelocation

namespace ParserProofs.Runtime.KIRLabelRelocationScan

structure Input where
  rows : Array UInt64
  hasExistingMax : Bool
  existingMax : UInt64

structure Result where
  valid : Bool
  targets : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

/-- Sign-extending decode of a 32-bit target pattern, matching the Swift
`Int32(bitPattern:)` interpretation of the wire words. -/
private def bitsToInt (bits : UInt64) : Int :=
  (bits.toUInt32.toInt32).toInt

/-- Two's-complement encode back to the low 32 bits. Values outside the
32-bit range wrap; those inputs overflow in the Swift implementation as
well, so the wrap is unobservable in practice. -/
private def intToBits (value : Int) : UInt64 :=
  UInt64.ofNat (value % (2^32)).toNat

private def decodeRow (words : Array UInt64) (row : Nat) : Option Row :=
  let kindWord := wordAt words (2 * row)
  let bits := wordAt words (2 * row + 1)
  if bits > 0xffffffff then
    none
  else
    match kindWord with
    | 0 => some ⟨.labelDef, bitsToInt bits⟩
    | 1 => some ⟨.jump, bitsToInt bits⟩
    | 2 => some ⟨.plainTarget, bitsToInt bits⟩
    | _ => none

-- @describe word ParserProofs.Runtime.KIRLabelRelocationScan.run
def run (input : Input) : Result :=
  let words := input.rows
  if words.size % 2 != 0 || input.existingMax > 0xffffffff then
    ⟨false, #[]⟩
  else
    let count := words.size / 2
    let decoded := (List.range count).map (decodeRow words)
    if decoded.any Option.isNone then
      ⟨false, #[]⟩
    else
      let rows := decoded.filterMap id
      let existingMax :=
        if input.hasExistingMax then some (bitsToInt input.existingMax) else none
      let relocated := relocate rows existingMax
      ⟨true, (relocated.map fun row => intToBits row.target).toArray⟩

end ParserProofs.Runtime.KIRLabelRelocationScan

end

section
/-
Record-shaped KIR label verification for the generated word binding.
Input: inlineOnly flag, failure budget, then rows of instruction ID, kind, target bits.
Output: valid flag then the failing instruction ids.
-/

open ParserProofs.KIRLabelVerification

namespace ParserProofs.Runtime.KIRLabelVerification

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  failures : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decodeRow (words : Array UInt64) (row : Nat) : Option Instruction :=
  let offset := 2 + row * 3
  let id := (wordAt words offset).toNat
  let kindWord := wordAt words (offset + 1)
  let target := wordAt words (offset + 2)
  if kindWord > 2 || target > 0xffffffff then
    none
  else
    let kind := match kindWord with
      | 0 => Kind.label
      | 1 => Kind.jump
      | _ => Kind.conditionalJump
    some ⟨id, kind, target.toUInt32.toInt32⟩

-- @describe word ParserProofs.Runtime.KIRLabelVerification.run
def run (input : ScanInput) : ScanResult :=
  let words := input.words
  let count := words.size
  let inlineOnly := wordAt words 0
  if count < 2 || (count - 2) % 3 != 0 || inlineOnly > 1 then
    ⟨0, #[]⟩
  else
    let budget := (wordAt words 1).toNat
    let rows := (count - 2) / 3
    let decoded := (List.range rows).map (decodeRow words)
    if decoded.any Option.isNone then
      ⟨0, #[]⟩
    else
      let instructions := decoded.filterMap id
      let failures := verify instructions (inlineOnly == 1) budget
      ⟨1, (failures.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.KIRLabelVerification

end

section
/-
Record-shaped KIR read-input planning for the generated scan binding. The
input is the serialized row tables decoded by the original reader monad; the
trailing array reproduces the original plan encoding. Malformed input reports
valid = 0.
-/

namespace ParserProofs.Runtime.KIRReadInput

open ParserProofs.KIRReadInput

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  output : Array UInt64

private def missing : UInt64 := 0xffffffffffffffff

private abbrev Reader := ReaderT (Array UInt64) (StateT Nat Option)

private def word : Reader UInt64 := do
  let words ← read
  let cursor ← get
  let value ← words[cursor]?
  set (cursor + 1)
  return value

private def rows (readRow : Reader α) : Reader (Array α) := do
  let count := (← word).toNat
  let words ← read
  let cursor ← get
  guard (count ≤ words.size - cursor)
  let mut values := #[]
  for _ in [0:count] do
    values := values.push (← readRow)
  return values

private def isID (value : UInt64) : Bool := value ≤ 0xffffffff

private def isIndex (value : UInt64) : Bool := value ≤ 0x7fffffff

private def optional (value : UInt64) : Option UInt64 :=
  if value == missing then none else some value

private def idWord : Reader UInt64 := do
  let value ← word
  guard (isID value)
  return value

private def indexWord : Reader Nat := do
  let value ← word
  guard (isIndex value)
  return value.toNat

private def sourceRange : Reader (Option SourceRange) := do
  let first ← word
  if first == missing then return none
  guard (isID first)
  let start ← word
  let last ← idWord
  let stop ← word
  guard (start ≤ 0x7fffffffffffffff && stop ≤ 0x7fffffffffffffff)
  guard (first != last || start ≤ stop)
  return some ⟨first, start, last, stop⟩

private def validValue (tag payload : UInt64) : Bool :=
  if tag ≤ 5 then true
  else if tag == 7 then payload ≤ 1
  else if tag ≤ 11 then isID payload
  else (tag == 12 || tag == 13) && payload == 0

private def expression : Reader Expression := do
  let arenaID ← indexWord
  let type := optional (← word)
  guard (type.all isID)
  let tag ← word
  let payload ← word
  guard (validValue tag payload)
  return ⟨arenaID, type, ⟨tag, payload⟩⟩

private def decodeOpcode (tag : UInt64) : Option Opcode :=
  #[.nop, .beginBlock, .endBlock, .label, .jump, .jumpIfEqual, .constValue, .binary, .unary,
    .nullAssert, .call, .virtualCall, .jumpIfNotNull, .copy, .storeGlobal, .loadGlobal, .rethrow,
    .returnIfEqual, .returnUnit, .returnValue][tag.toNat]?

private def validAttributes (opcode : Opcode) (attributes : Array UInt64) : Bool :=
  match opcode, attributes.toList with
  | .constValue, [tag, payload] => validValue tag payload
  | .binary, [op] => op ≤ 12
  | .unary, [op] => op ≤ 2
  | .loadGlobal, [symbol] | .storeGlobal, [symbol] => isID symbol
  | .call, [symbol, callee, throws, superCall, superType] =>
    (optional symbol).all isID && isID callee && throws ≤ 1 && superCall ≤ 1 &&
      (optional superType).all isID
  | .virtualCall, [symbol, callee, throws, dispatch, _, methodSlot] =>
    (optional symbol).all isID && isID callee && throws ≤ 1 &&
      (dispatch == 1 || dispatch == 2 || (dispatch == 0 && methodSlot == 0))
  | .constValue, _ | .binary, _ | .unary, _ | .loadGlobal, _ | .storeGlobal, _
  | .call, _ | .virtualCall, _ => false
  | _, rest => rest.isEmpty

private def validOperands (opcode : Opcode) (operands : Array (Option Nat)) : Bool :=
  match opcode with
  | .call | .virtualCall =>
    operands.size ≥ (if opcode = .call then 2 else 3) && (operands.extract 2 operands.size).all Option.isSome
  | _ =>
    let count := match opcode with
      | .jumpIfEqual | .unary | .nullAssert | .copy | .returnIfEqual => 2
      | .constValue | .jumpIfNotNull | .storeGlobal | .loadGlobal | .rethrow | .returnValue => 1
      | .binary => 3
      | _ => 0
    operands.size == count && operands.all Option.isSome

private def instruction : Reader Instruction := do
  let opcode ← decodeOpcode (← word)
  let label := optional (← word)
  let hasLabel := opcode = .label || opcode = .jump || opcode = .jumpIfEqual || opcode = .jumpIfNotNull
  guard (label.isSome == hasLabel && label.all isIndex)
  let operands ← rows do
    let operand := optional (← word)
    guard (operand.all isIndex)
    return operand.map UInt64.toNat
  guard (validOperands opcode operands)
  let attributes ← rows word
  guard (validAttributes opcode attributes)
  return ⟨opcode, label.map UInt64.toNat, operands, attributes, ← sourceRange⟩

-- Version, declaration, symbol, name, result type, flags, source range, and counted
-- parameter, expression, and instruction tables. Each instruction ends with its own range.
private def input : Reader ParserProofs.KIRReadInput.Input := do
  guard ((← word) == 1)
  let declaration ← indexWord
  let symbol ← idWord
  let name ← idWord
  let returnType ← idWord
  let flags ← word
  guard (flags ≤ 15)
  let range ← sourceRange
  let parameters ← rows do return ⟨← idWord, ← idWord⟩
  let expressions ← rows expression
  let instructions ← rows instruction
  return ⟨declaration, symbol, name, returnType, flags, range, parameters, expressions, instructions⟩

def decode (words : Array UInt64) : Option ParserProofs.KIRReadInput.Input := do
  let (parsed, cursor) ← (input.run words).run 0
  guard (cursor == words.size)
  return parsed

private def index (value : Option Nat) : UInt64 :=
  (value.map UInt64.ofNat).getD missing

private def rangeWords : Option SourceRange → Array UInt64
  | none => #[missing]
  | some range => #[range.startFile, range.startOffset, range.endFile, range.endOffset]

def encodeInput (input : ParserProofs.KIRReadInput.Input) : Array UInt64 := Id.run do
  let mut words := #[1, UInt64.ofNat input.declaration, input.symbol, input.name, input.returnType, input.flags]
  for rangeWord in rangeWords input.sourceRange do
    words := words.push rangeWord
  words := words.push (UInt64.ofNat input.parameters.size)
  for parameter in input.parameters do
    words := (words.push parameter.symbol).push parameter.type
  words := words.push (UInt64.ofNat input.expressions.size)
  for expression in input.expressions do
    words := ((words.push (UInt64.ofNat expression.arenaID)).push (expression.type.getD missing))
      |>.push expression.value.tag |>.push expression.value.payload
  words := words.push (UInt64.ofNat input.instructions.size)
  for instruction in input.instructions do
    words := ((words.push (UInt64.ofNat instruction.opcode.ctorIdx)).push (index instruction.label))
      |>.push (UInt64.ofNat instruction.operands.size)
    for operand in instruction.operands do
      words := words.push (index operand)
    words := words.push (UInt64.ofNat instruction.attributes.size)
    for attrWord in instruction.attributes do
      words := words.push attrWord
    for rangeWord in rangeWords instruction.location do
      words := words.push rangeWord
  return words

def encodePlan (plan : Plan) : Array UInt64 := Id.run do
  let mut words := (encodeInput plan.input).push (UInt64.ofNat plan.instructions.size)
  for instruction in plan.instructions do
    words := (words.push (index instruction.branch)).push (index instruction.fallthroughIndex)
    for operand in instruction.operands do
      words := words.push (index operand)
  return words

-- @describe word ParserProofs.Runtime.KIRReadInput.run
def run (input : Input) : Result :=
  match (decode input.words).bind plan with
  | none => ⟨0, #[]⟩
  | some result => ⟨1, encodePlan result⟩

end ParserProofs.Runtime.KIRReadInput

end

section

namespace ParserProofs.Runtime.NormalCompletionFFI

open ParserProofs.NormalCompletion

@[extern "kswiftk_lean_normal_completion_ask"]
opaque ask (context : USize) (query : UInt8) (index : USize) : IO Bool

private def queryTag : Query → UInt8
  | .isNothing => 0
  | .returnsThroughLambda => 1
  | .hasLambdaReturnTarget => 2
  | .primary => 3
  | .secondary => 4
  | .tail => 5
  | .alternative => 6
  | .isExhaustive => 7
  | .finallyBody => 8
  | .directBlockReturn => 9
  | .containsBlockReturn => 10
  | .guardedReceiver => 11
  | .hasInlineSignature => 12
  | .inlineBodyCompletes => 13

@[export kswiftk_lean_normal_completion_decide]
def decideFFI (context : USize) (tag : UInt8) (inlined : Bool) (count : USize) : IO UInt64 := do
  let shape : Option Shape := match tag with
    | 0 => some .leaf
    | 1 => some .returnExpr
    | 2 => some .primary
    | 3 => some .pair
    | 4 => some .ifExpr
    | 5 => some .whenExpr
    | 6 => some .tryExpr
    | 7 => some .block
    | 8 => some .indexed
    | 9 => some .call
    | _ => none
  let some shape := shape | return 2
  let completes ← ParserProofs.NormalCompletion.decide shape inlined count.toNat fun query index =>
    ask context (queryTag query) index.toUSize
  return if completes then 1 else 0

end ParserProofs.Runtime.NormalCompletionFFI

end

section
/-
Record-shaped stack map frame encoding for the generated word binding.
Input is the program counter list; output is the interleaved (pc, delta)
pairs exactly as the original ABI wrote them.
-/

namespace ParserProofs.Runtime.StackMapFramesScan

structure Input where
  pcs : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word ParserProofs.Runtime.StackMapFramesScan.run
def run (input : Input) : Result :=
  let pcs := input.pcs.toList.map UInt64.toNat
  let frames := ParserProofs.StackMapFrames.encodeFrames pcs
  ⟨(frames.flatMap fun frame => [UInt64.ofNat frame.pc, UInt64.ofNat frame.delta]).toArray⟩

end ParserProofs.Runtime.StackMapFramesScan

end

section

namespace ParserProofs.Runtime.TailResultConversion

structure ScanInput where
  bytes : ByteArray
  isVirtual : Bool
  hasSymbol : Bool
  isSuspendCall : Bool
  hasDerivedArgument : Bool
  hasResult : Bool

structure ScanResult where
  route : UInt8

def routeCode (route : ParserProofs.TailResultConversion.CallRoute) : UInt8 :=
  match route with
  | .reject => 0
  | .suspendedToken => 1
  | .forwardDerivedResult => 2

-- @describe word ParserProofs.Runtime.TailResultConversion.run
def run (input : ScanInput) : ScanResult :=
  ⟨routeCode (ParserProofs.TailResultConversion.classifyCall input.bytes.toList
    input.isVirtual input.hasSymbol input.isSuspendCall input.hasDerivedArgument input.hasResult)⟩

theorem run_matches_model (input : ScanInput) :
    (run input).route = routeCode (ParserProofs.TailResultConversion.classifyCall input.bytes.toList
      input.isVirtual input.hasSymbol input.isSuspendCall input.hasDerivedArgument input.hasResult) := rfl

end ParserProofs.Runtime.TailResultConversion

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.TailrecJoinPruning

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt8
  indices : Array UInt64

-- @describe word ParserProofs.Runtime.TailrecJoinPruning.run
def run (input : Input) : Result :=
  let count := (input.words.getD 0 0).toNat
  if input.words.size != 1 + 2 * count then ⟨0, #[]⟩ else
  let instructions := (Array.range count).map (ControlFlowBlocks.instructionAt input.words)
  ⟨1, (ParserProofs.TailrecJoinPruning.retainedIndices instructions).map UInt64.ofNat⟩

end ParserProofs.Runtime.TailrecJoinPruning

end

section

set_option warningAsError true

namespace ParserProofs.Runtime.TailrecPlanFFI

open ParserProofs.TailrecPlan

@[extern "kswiftk_lean_tailrec_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_tailrec_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

private def missing : UInt64 := 18446744073709551615

private def optionalID (word : UInt64) : Option UInt64 :=
  if word == missing then none else some word

private def decodeInstruction (tag a b : UInt64) : Instruction :=
  match tag.toNat with
  | 1 => .boundary
  | 2 => .nop
  | 3 => .jump a.toNat
  | 4 => .copy a b
  | 5 => .unit a
  | 6 => .unbox a b
  | 7 => .checkThrown a b.toNat
  | 8 => .returnValue a (b == 1)
  | 9 => .returnUnit
  | 10 => .rethrow a
  | _ => .other

@[export kswiftk_lean_tailrec_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let read := fun index : Nat => readInput context (UInt64.ofNat index)
  let count := inputCount.toNat
  if count < 4 then return missing
  let bodyCount := (read 3).toNat
  let bodyEnd := 4 + 3 * bodyCount
  if bodyEnd > count then return missing
  let mut body := #[]
  let mut cursor := 4
  while cursor < bodyEnd do
    body := body.push (decodeInstruction (read cursor) (read (cursor + 1)) (read (cursor + 2)))
    cursor := cursor + 3
  let mut calls := []
  while cursor < count do
    let maskStart := cursor + 7
    if maskStart > count then return missing
    let index := (read cursor).toNat
    let maskEnd := maskStart + (read (cursor + 6)).toNat
    if index >= bodyCount || maskEnd > count then return missing
    let mut masks := []
    for offset in [maskStart:maskEnd] do
      masks := read offset :: masks
    calls := {
      index
      callee := optionalID (read (cursor + 1))
      argumentCount := (read (cursor + 2)).toNat
      result := optionalID (read (cursor + 3))
      thrownResult := optionalID (read (cursor + 4))
      resultMatchesReturnType := read (cursor + 5) == 1
      defaultMasks := masks.reverse
    } :: calls
    cursor := maskEnd

  let plan := planCalls body (read 0) (read 1) (read 2).toNat calls.reverse
  let mut written := 0
  for (index, arguments) in plan do
    writeOutput context (UInt64.ofNat written) (UInt64.ofNat index)
    writeOutput context (UInt64.ofNat (written + 1)) (UInt64.ofNat arguments.snapshots.length)
    written := written + 2
    for slot in arguments.snapshots ++ arguments.writes do
      writeOutput context (UInt64.ofNat written) (UInt64.ofNat slot)
      written := written + 1
  return UInt64.ofNat written

end ParserProofs.Runtime.TailrecPlanFFI

end
