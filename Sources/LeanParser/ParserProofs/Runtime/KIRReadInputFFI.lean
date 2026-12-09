import ParserProofs.KIRReadInput

set_option warningAsError true

namespace ParserProofs.Runtime.KIRReadInputFFI

open ParserProofs.KIRReadInput

@[extern "kswiftk_lean_word_plan_read_input"]
opaque readInput (context : USize) (index : UInt64) : UInt64

@[extern "kswiftk_lean_word_plan_write_output"]
opaque writeOutput (context : USize) (index value : UInt64) : IO Unit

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
private def input : Reader Input := do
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

def decode (words : Array UInt64) : Option Input := do
  let (parsed, cursor) ← (input.run words).run 0
  guard (cursor == words.size)
  return parsed

private def index (value : Option Nat) : UInt64 :=
  (value.map UInt64.ofNat).getD missing

private def rangeWords : Option SourceRange → Array UInt64
  | none => #[missing]
  | some range => #[range.startFile, range.startOffset, range.endFile, range.endOffset]

def encodeInput (input : Input) : Array UInt64 := Id.run do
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
    words := ((words.push (UInt64.ofNat instruction.opcode.toCtorIdx)).push (index instruction.label))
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

@[export kswiftk_lean_kir_read_plan_compute]
def compute (context : USize) (inputCount : UInt64) : IO UInt64 := do
  let mut values := #[]
  for i in [0:inputCount.toNat] do
    values := values.push (readInput context (UInt64.ofNat i))
  let some result := (decode values).bind plan | return missing
  let words := encodePlan result
  for i in [0:words.size] do
    writeOutput context (UInt64.ofNat i) words[i]!
  return UInt64.ofNat words.size

end ParserProofs.Runtime.KIRReadInputFFI
