import ParserProofs.JVMMethodInput

set_option warningAsError true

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

@[export kswiftk_lean_jvm_method_input_round_trip]
def roundTrip (input : Array Nat) : Option (Array Nat) := do
  let (encoded, layout) ← checkedSnapshot input
  let mut output := encoded ++ encodeText layout.descriptor ++ #[layout.maxLocals] ++ layout.parameterSlots
  for range in layout.handlers do
    output := output.push range.start |>.push range.stop |>.push range.target
  return output

end ParserProofs.Runtime.JVMMethodInputFFI
