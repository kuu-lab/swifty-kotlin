import Init.Data.Array.BinSearch
import Init.Data.Array.QSort

set_option warningAsError true

namespace ParserProofs.JVMMethodInput

inductive SlotKind where
  | integer | float | long | double | reference
  deriving DecidableEq

def SlotKind.width : SlotKind → Nat
  | .long | .double => 2
  | _ => 1

def internalName (name : String) : Bool :=
  (name.splitOn "/").all fun part =>
    !part.isEmpty && !part.toList.any (fun c => c == '.' || c == ';' || c == '[')

def scalarKind : List Char → Option SlotKind
  | ['B'] | ['C'] | ['I'] | ['S'] | ['Z'] => some .integer
  | ['F'] => some .float
  | ['J'] => some .long
  | ['D'] => some .double
  | 'L' :: name =>
    match name.reverse with
    | ';' :: reversed => if internalName (String.ofList reversed.reverse) then some .reference else none
    | _ => none
  | _ => none

def fieldKind (descriptor : String) : Option SlotKind := do
  let characters := descriptor.toList
  let element := characters.dropWhile (· == '[')
  let kind ← scalarKind element
  let dimensions := characters.length - element.length
  if dimensions > 255 then none else some (if dimensions == 0 then kind else .reference)

structure Value where
  slot : Nat
  descriptor : String
  refinement : String
  deriving Inhabited

structure Instruction where
  opcode : String
  label : Option Nat
  operands : Array Value
  payload : Array Nat
  deriving Inhabited

structure Handler where
  start : Nat
  stop : Nat
  target : Nat
  catchType : Option String
  deriving Inhabited

structure Method where
  owner : String
  name : String
  isInstance : Bool
  isConstructor : Bool
  isSuspend : Bool
  isAbstract : Bool
  parameters : Array String
  result : String
  parameterCount : Nat
  locals : Array Value
  continuation : Option Value
  instructions : Array Instruction
  handlers : Array Handler

def Method.descriptor (method : Method) : String :=
  "(" ++ String.join method.parameters.toList ++ ")" ++ method.result

structure ProtectedRange where
  start : Nat
  stop : Nat
  target : Nat
  deriving Inhabited, BEq, Repr

structure Layout where
  descriptor : String
  parameterSlots : Array Nat
  maxLocals : Nat
  handlers : Array ProtectedRange

def parameterLayout (method : Method) : Option (Array Nat) := do
  let mut slot := if method.isInstance then 1 else 0
  let mut slots := #[]
  for parameter in method.parameters do
    let kind ← fieldKind parameter
    slots := slots.push slot
    slot := slot + kind.width
  if slot > 255 then none else some slots

def localKinds (locals : Array Value) : Option (Array (Option SlotKind)) := do
  let mut kinds := #[]
  for entry in locals do
    let kind ← fieldKind entry.descriptor
    let stop := entry.slot + kind.width
    if entry.slot < kinds.size || stop > 65535 then return ← none
    kinds := kinds ++ Array.replicate (entry.slot - kinds.size) none
    kinds := kinds.push (some kind)
    if kind.width == 2 then kinds := kinds.push none
  return kinds

def matchesParameters (method : Method) (slots : Array Nat) : Bool :=
  let receiverCount := if method.isInstance then 1 else 0
  method.parameterCount == receiverCount + slots.size &&
  (!method.isInstance ||
    (method.locals[0]?.any fun entry => entry.slot == 0 && entry.descriptor == "L" ++ method.owner ++ ";")) &&
  (List.range slots.size).all fun index =>
    method.locals[index + receiverCount]?.any fun entry =>
      entry.slot == slots[index]! && entry.descriptor == method.parameters[index]!

-- A narrowed reference and an int-like view can denote the same physical local.
-- A category-2 tail is never a local start.
def hasLocal (kinds : Array (Option SlotKind)) (value : Value) : Bool :=
  match kinds[value.slot]?.join, fieldKind value.descriptor with
  | some stored, some operand => decide (stored = operand)
  | _, _ => false

def Instruction.isDefinition (instruction : Instruction) : Bool :=
  ["label", "regionBoundary", "exceptionHandler"].contains instruction.opcode

def Instruction.isBranch (instruction : Instruction) : Bool :=
  ["jump", "jumpIfFalse", "defaultArgument"].contains instruction.opcode

def Instruction.validArity (instruction : Instruction) : Bool :=
  let count := instruction.operands.size
  match instruction.opcode with
  | "initializeClass" | "regionBoundary" | "inlineFinallyMarker" | "label" | "jump" => count == 0
  | "constant" | "callableSignature" | "classLiteral" | "allocate" | "getStatic" | "putStatic"
  | "throwValue" | "monitor" | "jumpIfFalse" | "defaultArgument" => count == 1
  | "copy" | "unary" | "getField" | "putField" | "newArray" | "arrayLength" | "instanceOf" => count == 2
  | "binary" | "referenceCompare" | "arrayGet" | "arraySet" => count == 3
  | "reifiedOperation" => count == 1 || count == 2
  | "print" | "returnValue" => count <= 1
  | "invokeDynamic" => count > 0
  | "exceptionHandler" =>
    instruction.operands[0]?.any fun value =>
      match fieldKind value.descriptor with
      | some .reference => true
      | _ => false
  | "call" | "abandonAllocations" | "foreignCall" => true
  | _ => false

def labelIndex (instructions : Array Instruction) : Option (Array (Nat × Nat)) := do
  let mut labels := #[]
  for pc in [:instructions.size] do
    let instruction := instructions[pc]!
    if instruction.isDefinition then
      let label ← instruction.label
      labels := labels.push (label, pc)
  let sorted := labels.qsort fun a b => a.1 < b.1
  if (List.range (sorted.size - 1)).all (fun i => sorted[i]!.1 < sorted[i + 1]!.1)
  then some sorted else none

def resolveLabel (method : Method) (labels : Array (Nat × Nat)) (label : Nat)
    (accepts : Instruction → Bool) : Option Nat := do
  let (_, pc) ← labels.binSearch (label, 0) fun a b => a.1 < b.1
  let instruction ← method.instructions[pc]?
  if instruction.label == some label && accepts instruction then some pc else none

def validInstruction (method : Method) (kinds : Array (Option SlotKind))
    (labels : Array (Nat × Nat)) (instruction : Instruction) : Bool :=
  instruction.validArity && instruction.operands.all (hasLocal kinds) &&
    if instruction.isBranch then
      instruction.label.any fun label => (resolveLabel method labels label (·.isDefinition)).isSome
    else instruction.label.isSome == instruction.isDefinition

def resolveHandler (method : Method) (labels : Array (Nat × Nat))
    (handler : Handler) : Option ProtectedRange := do
  let start ← resolveLabel method labels handler.start (·.isDefinition)
  let stop ← resolveLabel method labels handler.stop (·.isDefinition)
  let target ← resolveLabel method labels handler.target (·.opcode == "exceptionHandler")
  -- These are instruction ordinals. Multiple anchors can later share a bytecode PC.
  if start <= stop && (handler.catchType.all internalName)
  then some ⟨start, stop, target⟩ else none

def inProtectedRange (range : ProtectedRange) (pc : Nat) : Bool :=
  range.start <= pc && pc < range.stop

def validate (method : Method) : Option Layout := do
  if !internalName method.owner ||
      !(method.result == "V" || (fieldKind method.result).isSome) ||
      (method.isConstructor && (!method.isInstance || method.name != "<init>" || method.result != "V"))
  then return ← none
  let parameterSlots ← parameterLayout method
  let kinds ← localKinds method.locals
  if method.isAbstract then
    if !method.instructions.isEmpty || !method.handlers.isEmpty || method.continuation.isSome
    then return ← none
    return ⟨method.descriptor, parameterSlots, 0, #[]⟩
  if !matchesParameters method parameterSlots || !method.continuation.all (hasLocal kinds)
  then return ← none
  let labels ← labelIndex method.instructions
  if !method.instructions.all (validInstruction method kinds labels) then return ← none
  let handlers ← method.handlers.mapM (resolveHandler method labels)
  return ⟨method.descriptor, parameterSlots, kinds.size, handlers⟩

theorem resolved_label_exists {method : Method} {labels : Array (Nat × Nat)} {label pc : Nat}
    {accepts : Instruction → Bool} (resolved : resolveLabel method labels label accepts = some pc) :
    ∃ instruction, method.instructions[pc]? = some instruction ∧
      instruction.label = some label ∧ accepts instruction = true := by
  unfold resolveLabel at resolved
  cases h : labels.binSearch (label, 0) (fun a b => a.1 < b.1) with
  | none => simp [h] at resolved
  | some entry =>
    rcases entry with ⟨key, position⟩
    cases hi : method.instructions[position]? with
    | none => simp [h, hi] at resolved
    | some instruction =>
      simp [h, hi] at resolved
      rcases resolved with ⟨facts, rfl⟩
      exact ⟨instruction, hi, facts⟩

theorem valid_operand_has_local {method : Method} {kinds : Array (Option SlotKind)}
    {labels : Array (Nat × Nat)} {instruction : Instruction} {operand : Value}
    (valid : validInstruction method kinds labels instruction = true)
    (member : operand ∈ instruction.operands) :
    ∃ kind, kinds[operand.slot]?.join = some kind ∧ fieldKind operand.descriptor = some kind := by
  have allValid := (Bool.and_eq_true_iff.mp (Bool.and_eq_true_iff.mp valid).1).2
  have localValid := Array.all_eq_true_iff_forall_mem.mp allValid operand member
  unfold hasLocal at localValid
  split at localValid
  · rename_i stored operandKind storedFound operandFound
    have same := of_decide_eq_true localValid
    subst operandKind
    exact ⟨stored, storedFound, operandFound⟩
  · contradiction

theorem valid_branch_has_definition {method : Method} {kinds : Array (Option SlotKind)}
    {labels : Array (Nat × Nat)} {instruction : Instruction} {label : Nat}
    (valid : validInstruction method kinds labels instruction = true)
    (branch : instruction.isBranch = true) (target : instruction.label = some label) :
    ∃ (pc : Nat) (definition : Instruction), method.instructions[pc]? = some definition ∧
      definition.label = some label ∧ definition.isDefinition = true := by
  have found := (Bool.and_eq_true_iff.mp valid).2
  simp [branch, target] at found
  cases resolved : resolveLabel method labels label (·.isDefinition) with
  | none => simp [resolved] at found
  | some pc => exact ⟨pc, resolved_label_exists resolved⟩

theorem resolved_handler_has_ordered_anchors {method : Method} {labels : Array (Nat × Nat)}
    {handler : Handler} {range : ProtectedRange}
    (resolved : resolveHandler method labels handler = some range) :
    range.start ≤ range.stop ∧
      (∃ start, method.instructions[range.start]? = some start ∧
        start.label = some handler.start ∧ start.isDefinition = true) ∧
      (∃ stop, method.instructions[range.stop]? = some stop ∧
        stop.label = some handler.stop ∧ stop.isDefinition = true) ∧
      (∃ target, method.instructions[range.target]? = some target ∧
        target.label = some handler.target ∧ target.opcode = "exceptionHandler") := by
  unfold resolveHandler at resolved
  cases startFound : resolveLabel method labels handler.start (·.isDefinition) with
  | none => simp [startFound] at resolved
  | some start =>
    cases stopFound : resolveLabel method labels handler.stop (·.isDefinition) with
    | none => simp [startFound, stopFound] at resolved
    | some stop =>
      cases targetFound : resolveLabel method labels handler.target (·.opcode == "exceptionHandler") with
      | none => simp [startFound, stopFound, targetFound] at resolved
      | some target =>
        simp [startFound, stopFound, targetFound] at resolved
        obtain ⟨⟨ordered, _⟩, rfl⟩ := resolved
        refine ⟨ordered, resolved_label_exists startFound, resolved_label_exists stopFound, ?_⟩
        simpa using resolved_label_exists targetFound

theorem protected_range_excludes_end (range : ProtectedRange) :
    inProtectedRange range range.stop = false := by
  simp [inProtectedRange]

end ParserProofs.JVMMethodInput
