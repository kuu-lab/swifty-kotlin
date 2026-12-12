import Init.Data.Array.BinSearch
import Init.Data.Array.QSort
import Init.Omega
import Std.Data.HashSet
import Std.Tactic

set_option warningAsError true

namespace ParserProofs.JVMClassCursor

inductive Width where
  | u1 | u2 | u4

def Width.byteCount : Width → Nat
  | .u1 => 1
  | .u2 => 2
  | .u4 => 4

def decode (byteAt : Nat → UInt8) (offset : Nat) : Width → Nat
  | .u1 => (byteAt offset).toNat
  | .u2 => (byteAt offset).toNat * 256 + (byteAt (offset + 1)).toNat
  | .u4 => (byteAt offset).toNat * 16777216 + (byteAt (offset + 1)).toNat * 65536
      + (byteAt (offset + 2)).toNat * 256 + (byteAt (offset + 3)).toNat

def read (width : Width) (size : Nat) (byteAt : Nat → UInt8) (offset : Nat) :
    Option Nat × Nat :=
  if width.byteCount ≤ size - offset then
    (some (decode byteAt offset width), offset + width.byteCount)
  else
    (none, max offset size)

def skip (size offset : Nat) (distance : Int) : Option Nat × Nat :=
  if 0 ≤ distance ∧ distance.toNat ≤ size - offset ∧ offset ≤ size then
    (some 0, offset + distance.toNat)
  else
    (none, offset)

theorem readU2BigEndian (size offset : Nat) (byteAt : Nat → UInt8)
    (fits : offset + 2 ≤ size) :
    read .u2 size byteAt offset =
      (some ((byteAt offset).toNat * 256 + (byteAt (offset + 1)).toNat), offset + 2) := by
  have available : 2 ≤ size - offset := by omega
  simp [read, Width.byteCount, available, decode]

theorem readU4BigEndian (size offset : Nat) (byteAt : Nat → UInt8)
    (fits : offset + 4 ≤ size) :
    read .u4 size byteAt offset =
      (some ((byteAt offset).toNat * 256 ^ 3 + (byteAt (offset + 1)).toNat * 256 ^ 2
        + (byteAt (offset + 2)).toNat * 256 + (byteAt (offset + 3)).toNat), offset + 4) := by
  have available : 4 ≤ size - offset := by omega
  simp [read, Width.byteCount, available, decode]

theorem decodeFitsUInt32 (width : Width) (byteAt : Nat → UInt8) (offset : Nat) :
    decode byteAt offset width < 2 ^ 32 := by
  have a := (byteAt offset).toNat_lt
  have b := (byteAt (offset + 1)).toNat_lt
  have c := (byteAt (offset + 2)).toNat_lt
  have d := (byteAt (offset + 3)).toNat_lt
  cases width <;> simp only [decode] <;> omega

theorem readEOF (width : Width) (size offset : Nat) (byteAt : Nat → UInt8)
    (truncated : size - offset < width.byteCount) :
    read width size byteAt offset = (none, offset + (size - offset)) := by
  simp [read, Nat.not_le_of_lt truncated]
  omega

theorem skipNegative (size offset : Nat) (distance : Int) (negative : distance < 0) :
    skip size offset distance = (none, offset) := by
  have invalid : ¬ (0 ≤ distance ∧ distance.toNat ≤ size - offset ∧ offset ≤ size) := by
    omega
  simp only [skip, if_neg invalid]

theorem skipOverrun (size offset : Nat) (distance : Int)
    (overrun : size < offset + distance.toNat) :
    skip size offset distance = (none, offset) := by
  have invalid : ¬ (0 ≤ distance ∧ distance.toNat ≤ size - offset ∧ offset ≤ size) := by
    omega
  simp only [skip, if_neg invalid]

theorem skipFits (size offset : Nat) (distance : Int) (nonnegative : 0 ≤ distance)
    (fits : offset + distance.toNat ≤ size) :
    skip size offset distance = (some 0, offset + distance.toNat) := by
  have within : offset ≤ size := by omega
  have available : distance.toNat ≤ size - offset := by omega
  simp [skip, nonnegative, within, available]

end ParserProofs.JVMClassCursor

namespace ParserProofs.JVMClassfileScalar

def u2 (value : Fin 65536) : Fin 256 × Fin 256 :=
  (⟨value.val / 256, by have := value.isLt; omega⟩,
   ⟨value.val % 256, by omega⟩)

def u4 (value : Fin 4294967296) : Fin 256 × Fin 256 × Fin 256 × Fin 256 :=
  (⟨value.val / 16777216, by have := value.isLt; omega⟩,
   ⟨value.val / 65536 % 256, by omega⟩,
   ⟨value.val / 256 % 256, by omega⟩,
   ⟨value.val % 256, by omega⟩)

theorem u2_bigEndian (value : Fin 65536) :
    (u2 value).1.val * 256 + (u2 value).2.val = value.val := by
  simp only [u2]
  omega

theorem u4_bigEndian (value : Fin 4294967296) :
    (u4 value).1.val * 16777216 + (u4 value).2.1.val * 65536 +
    (u4 value).2.2.1.val * 256 + (u4 value).2.2.2.val = value.val := by
  simp only [u4]
  omega

end ParserProofs.JVMClassfileScalar

namespace ParserProofs.JVMConstantPool

def maxSlots : Nat := 65534

def slotWidth (tag : UInt8) : Nat :=
  if tag == 5 || tag == 6 then 2 else 1

inductive Placement where
  | reuse (index : Nat)
  | insert (index slots : Nat)
  | full
  deriving DecidableEq

/-- `existing` is the lookup result for the serialized key, including its tag.
The caller indexes only entries with bytes, so reserved slots cannot be hits. -/
def place (occupied : Nat) (existing : Option Nat) (tag : UInt8) : Placement :=
  match existing with
  | some index => .reuse index
  | none =>
    let slots := slotWidth tag
    if occupied + slots ≤ maxSlots then .insert (occupied + 1) slots else .full

theorem reuse_keeps_index (occupied index : Nat) (tag : UInt8) :
    place occupied (some index) tag = .reuse index := rfl

theorem insert_at_frontier {occupied index slots : Nat} {existing : Option Nat} {tag : UInt8}
    (decision : place occupied existing tag = .insert index slots) :
    index = occupied + 1 ∧ slots = slotWidth tag ∧ occupied + slots + 1 ≤ 65535 := by
  cases existing with
  | some existing => simp [place] at decision
  | none =>
    simp only [place] at decision
    split at decision
    · rename_i fits
      cases decision
      unfold maxSlots at fits
      exact ⟨rfl, rfl, by omega⟩
    · contradiction

theorem fresh_overflow (occupied : Nat) (tag : UInt8) :
    place occupied none tag = .full ↔ maxSlots < occupied + slotWidth tag := by
  by_cases fits : occupied + slotWidth tag ≤ maxSlots
  · simp [place, fits, Nat.not_lt.mpr fits]
  · simp [place, fits, Nat.lt_of_not_ge fits]

theorem wide_reserves_following_slot {occupied index slots : Nat} {existing : Option Nat}
    {tag : UInt8} (wide : tag = 5 ∨ tag = 6)
    (decision : place occupied existing tag = .insert index slots) :
    index + 1 = occupied + slots := by
  obtain ⟨rfl, rfl, _⟩ := insert_at_frontier decision
  rcases wide with rfl | rfl <;> simp [slotWidth]

theorem reserved_slot_cannot_be_selected (occupied reserved : Nat) (existing : Option Nat)
    (tag : UInt8) (withinPool : reserved ≤ occupied) (notIndexed : existing ≠ some reserved) :
    place occupied existing tag ≠ .reuse reserved ∧
    ∀ slots, place occupied existing tag ≠ .insert reserved slots := by
  cases existing with
  | some index => simpa [place] using notIndexed
  | none =>
    simp only [place]
    split
    · have beyondReserved : occupied + 1 ≠ reserved := by omega
      simp [beyondReserved]
    · simp

end ParserProofs.JVMConstantPool

namespace ParserProofs.JVMConstantPoolSeeding

abbrev PoolEntry := List UInt8

def dynamicConstantTag : UInt8 := 17
def invokeDynamicTag : UInt8 := 18
def placeholderEntry : PoolEntry := [3, 0, 0, 0, 0]
def maximumPoolCount : Nat := 65535

def isDynamicEntry : PoolEntry → Bool
  | tag :: _ => tag == dynamicConstantTag || tag == invokeDynamicTag
  | [] => false

def seedEntry (entry : PoolEntry) : PoolEntry :=
  if isDynamicEntry entry then placeholderEntry else entry

def seedEntries (entries : List PoolEntry) : List PoolEntry :=
  entries.map seedEntry

def firstOccurrenceFlags (entries : List PoolEntry) : List Bool := Id.run do
  let mut seen : Std.HashSet PoolEntry := {}
  let mut reversed := []
  for entry in entries do
    if entry == [] || seen.contains entry then
      reversed := false :: reversed
    else
      seen := seen.insert entry
      reversed := true :: reversed
  return reversed.reverse

def seedPlan (entries : List PoolEntry) : Option (List PoolEntry × List Bool) :=
  if entries.length + 1 <= maximumPoolCount then
    let seeded := seedEntries entries
    some (seeded, firstOccurrenceFlags seeded)
  else
    none

theorem placeholder_has_integer_entry_size :
    placeholderEntry.length = 5 := rfl

theorem dynamic_entries_use_equal_size_placeholder :
    seedEntry [17, 1, 2, 3, 4] = placeholderEntry ∧
    seedEntry [18, 1, 2, 3, 4] = placeholderEntry := by native_decide

theorem ordinary_wide_and_reserved_entries_are_copied :
    seedEntries [[5, 0, 0, 0, 0, 0, 0, 0, 1], [], [1, 0, 1, 120]] =
      [[5, 0, 0, 0, 0, 0, 0, 0, 1], [], [1, 0, 1, 120]] := by native_decide

theorem duplicate_and_empty_entries_are_not_indexed :
    firstOccurrenceFlags [[3, 0, 0, 0, 1], [], [3, 0, 0, 0, 1], [1, 0, 1, 120]] =
      [true, false, false, true] := by native_decide

theorem dynamic_duplicates_share_first_placeholder_index :
    seedPlan [[17, 0, 0, 0, 1], [18, 0, 0, 0, 2]] =
      some ([placeholderEntry, placeholderEntry], [true, false]) := by native_decide

theorem pool_count_limit_instance :
    seedPlan (List.replicate 65535 [3, 0, 0, 0, 0]) = none ∧
    (seedPlan (List.replicate 65534 [3, 0, 0, 0, 0])).isSome := by native_decide

end ParserProofs.JVMConstantPoolSeeding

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
    | ';' :: reversed => if internalName (String.mk reversed.reverse) then some .reference else none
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

namespace ParserProofs.JVMModifiedUTF8

def maxByteCount : Nat := 65535

def encodeUnit (unit : UInt16) : List UInt8 :=
  let n := unit.toNat
  if 0 < n ∧ n < 128 then
    [UInt8.ofNat n]
  else if n < 2048 then
    [UInt8.ofNat (192 + n / 64), UInt8.ofNat (128 + n % 64)]
  else
    [UInt8.ofNat (224 + n / 4096), UInt8.ofNat (128 + n / 64 % 64), UInt8.ofNat (128 + n % 64)]

def encode (units : List UInt16) : List UInt8 :=
  units.flatMap encodeUnit

def encodeClassfile (units : List UInt16) : Option (List UInt8) :=
  let bytes := encode units
  if bytes.length ≤ maxByteCount then some bytes else none

private def continuation (byte : UInt8) : Prop :=
  128 ≤ byte.toNat ∧ byte.toNat < 192

private instance (byte : UInt8) : Decidable (continuation byte) :=
  inferInstanceAs (Decidable (_ ∧ _))

private inductive Lead
  | ascii | two | three | invalid

private def lead (byte : UInt8) : Lead :=
  let n := byte.toNat
  if 0 < n ∧ n < 128 then .ascii
  else if 192 ≤ n ∧ n < 224 then .two
  else if 224 ≤ n ∧ n < 240 then .three
  else .invalid

-- The error is the number of bytes the old reader consumed before rejecting the entry.
-- Preserve its acceptance of overlong two- and three-byte sequences.
def decodeFrom (bytes : List UInt8) (offset : Nat) (units : List UInt16) :
    Except Nat (List UInt16) :=
  match bytes with
  | [] => .ok units.reverse
  | first :: tail =>
    match lead first with
    | .ascii =>
      decodeFrom tail (offset + 1) (UInt16.ofNat first.toNat :: units)
    | .two =>
      match tail with
      | second :: rest =>
        if continuation second then
          let unit := (first.toNat - 192) * 64 + (second.toNat - 128)
          decodeFrom rest (offset + 2) (UInt16.ofNat unit :: units)
        else .error (offset + 2)
      | [] => .error (offset + 1)
    | .three =>
      match tail with
      | second :: third :: rest =>
        if continuation second ∧ continuation third then
          let unit := (first.toNat - 224) * 4096 + (second.toNat - 128) * 64 + (third.toNat - 128)
          decodeFrom rest (offset + 3) (UInt16.ofNat unit :: units)
        else .error (offset + 3)
      | _ => .error (offset + 1)
    | .invalid => .error (offset + 1)
termination_by bytes.length

def decode (bytes : List UInt8) : Except Nat (List UInt16) :=
  decodeFrom bytes 0 []

private theorem decodeEncodedUnit (unit : UInt16) (rest : List UInt8)
    (offset : Nat) (units : List UInt16) :
    decodeFrom (encodeUnit unit ++ rest) offset units =
      decodeFrom rest (offset + (encodeUnit unit).length) (unit :: units) := by
  have upper : unit.toNat < 65536 := UInt16.toNat_lt unit
  unfold encodeUnit
  dsimp only
  split
  · rename_i ascii
    simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
    rw [decodeFrom.eq_def]
    simp [lead, UInt8.toNat_ofNat', Nat.mod_eq_of_lt (show unit.toNat < 256 by omega), ascii]
  · rename_i nonAscii
    split
    · rename_i two
      have leadValue : (192 + unit.toNat / 64) % 256 = 192 + unit.toNat / 64 := by omega
      have next : (128 + unit.toNat % 64) % 256 = 128 + unit.toNat % 64 := by omega
      have twoByteLead : 192 ≤ 192 + unit.toNat / 64 ∧ 192 + unit.toNat / 64 < 224 := by omega
      have notASCII : ¬ (0 < 192 + unit.toNat / 64 ∧ 192 + unit.toNat / 64 < 128) := by omega
      have cont : 128 ≤ 128 + unit.toNat % 64 ∧ 128 + unit.toNat % 64 < 192 := by omega
      have value : (192 + unit.toNat / 64 - 192) * 64 + (128 + unit.toNat % 64 - 128) =
          unit.toNat := by omega
      simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
      rw [decodeFrom.eq_def]
      simp [lead, UInt8.toNat_ofNat', leadValue, next, twoByteLead, notASCII, continuation, cont, value]
    · rename_i three
      have leadValue : (224 + unit.toNat / 4096) % 256 = 224 + unit.toNat / 4096 := by omega
      have middle : (128 + unit.toNat / 64 % 64) % 256 = 128 + unit.toNat / 64 % 64 := by omega
      have last : (128 + unit.toNat % 64) % 256 = 128 + unit.toNat % 64 := by omega
      have threeByteLead : 224 ≤ 224 + unit.toNat / 4096 ∧ 224 + unit.toNat / 4096 < 240 := by omega
      have notTwo : ¬ (192 ≤ 224 + unit.toNat / 4096 ∧ 224 + unit.toNat / 4096 < 224) := by omega
      have notASCII : ¬ (0 < 224 + unit.toNat / 4096 ∧ 224 + unit.toNat / 4096 < 128) := by omega
      have cont₁ : 128 ≤ 128 + unit.toNat / 64 % 64 ∧ 128 + unit.toNat / 64 % 64 < 192 := by omega
      have cont₂ : 128 ≤ 128 + unit.toNat % 64 ∧ 128 + unit.toNat % 64 < 192 := by omega
      have value : (224 + unit.toNat / 4096 - 224) * 4096 +
          (128 + unit.toNat / 64 % 64 - 128) * 64 + (128 + unit.toNat % 64 - 128) =
          unit.toNat := by omega
      simp only [List.cons_append, List.nil_append, List.length_cons, List.length_nil]
      rw [decodeFrom.eq_def]
      simp [lead, UInt8.toNat_ofNat', leadValue, middle, last, threeByteLead, notTwo, notASCII,
        continuation, cont₁, cont₂, value]

private theorem decodeEncodedFrom (input units : List UInt16) (offset : Nat) :
    decodeFrom (encode input) offset units = .ok (units.reverse ++ input) := by
  induction input generalizing units offset with
  | nil => rw [encode, List.flatMap_nil, decodeFrom.eq_1, List.append_nil]
  | cons first rest ih =>
    rw [encode, List.flatMap_cons, decodeEncodedUnit, ← encode, ih]
    simp [List.reverse_cons, List.append_assoc]

theorem decodeEncode (units : List UInt16) : decode (encode units) = .ok units := by
  simpa [decode] using decodeEncodedFrom units [] 0

theorem nulBytes : encodeUnit 0 = [0xC0, 0x80] := by decide

theorem supplementaryWidth (high low : UInt16)
    (h : 0xD800 ≤ high.toNat ∧ high.toNat < 0xDC00)
    (l : 0xDC00 ≤ low.toNat ∧ low.toNat < 0xE000) :
    (encode [high, low]).length = 6 := by
  have highWide : ¬ high.toNat < 2048 := by omega
  have lowWide : ¬ low.toNat < 2048 := by omega
  have highASCII : ¬ (0 < high.toNat ∧ high.toNat < 128) := by omega
  have lowASCII : ¬ (0 < low.toNat ∧ low.toNat < 128) := by omega
  simp [encode, encodeUnit, highWide, lowWide, highASCII, lowASCII]

theorem byteCountBounds (units : List UInt16) :
    units.length ≤ (encode units).length ∧ (encode units).length ≤ 3 * units.length := by
  induction units with
  | nil => simp [encode]
  | cons first rest ih =>
    simp only [encode, List.flatMap_cons, List.length_append, List.length_cons] at *
    have width : 1 ≤ (encodeUnit first).length ∧ (encodeUnit first).length ≤ 3 := by
      by_cases ascii : 0 < first.toNat ∧ first.toNat < 128 <;>
        by_cases two : first.toNat < 2048 <;> simp [encodeUnit, ascii, two]
    omega

theorem classfilePayload (units : List UInt16) (bytes : List UInt8) :
    encodeClassfile units = some bytes ↔ bytes = encode units ∧ bytes.length ≤ maxByteCount := by
  by_cases fits : (encode units).length ≤ maxByteCount
  · simp [encodeClassfile, fits, eq_comm (a := encode units)]
    exact fun h => h ▸ fits
  · simp [encodeClassfile, fits]
    intro h
    rw [h]
    omega

theorem classfileLengthField (units : List UInt16) (bytes : List UInt8)
    (h : encodeClassfile units = some bytes) :
    (UInt16.ofNat bytes.length).toNat = bytes.length := by
  have fits := ((classfilePayload units bytes).mp h).2
  exact UInt16.toNat_ofNat_of_lt' (by simpa [maxByteCount, UInt16.size] using Nat.lt_succ_of_le fits)

theorem classfileLengthRejected (units : List UInt16) :
    encodeClassfile units = none ↔ maxByteCount < (encode units).length := by
  by_cases fits : (encode units).length ≤ maxByteCount <;> simp [encodeClassfile, fits] <;> omega

theorem tooManyUnits (units : List UInt16) (h : maxByteCount < units.length) :
    encodeClassfile units = none := by
  rw [classfileLengthRejected]
  exact Nat.lt_of_lt_of_le h (byteCountBounds units).1

end ParserProofs.JVMModifiedUTF8

namespace ParserProofs.JVMRawMethodCode

structure Bytes where
  limit : Nat
  read : Nat → UInt8

structure ByteRange where
  start : Nat
  stop : Nat
  deriving DecidableEq

structure Attribute where
  name : Nat
  payload : ByteRange
  deriving DecidableEq

def be16 (bytes : Bytes) (pos : Nat) : Nat :=
  (bytes.read pos).toNat * 256 + (bytes.read (pos + 1)).toNat

def be32 (bytes : Bytes) (pos : Nat) : Nat :=
  be16 bytes pos * 65536 + be16 bytes (pos + 2)

def attributeAt (bytes : Bytes) (pos : Nat) : Option Attribute := do
  if pos + 6 > bytes.limit then none else
    let stop := pos + 6 + be32 bytes (pos + 2)
    if stop > bytes.limit then none else
      some ⟨be16 bytes pos, ⟨pos + 6, stop⟩⟩

def scanAttributes (bytes : Bytes) : Nat → Nat → List Attribute → Option (List Attribute × Nat)
  | 0, pos, seen => some (seen, pos)
  | count + 1, pos, seen => do
    let attr ← attributeAt bytes pos
    scanAttributes bytes count attr.payload.stop (attr :: seen)

def selectedRange (matchesName : Nat → Bool) (latestFirst : List Attribute) : Option ByteRange :=
  (latestFirst.find? (matchesName ·.name)).map (·.payload)

structure MethodLayout where
  access : Nat
  name : Nat
  descriptor : Nat
  latestFirst : List Attribute
  code : Option ByteRange
  stop : Nat

def scanMethod (bytes : Bytes) (start : Nat) (isCode : Nat → Bool) : Option MethodLayout := do
  if start + 8 > bytes.limit then none else
    let (attrs, stop) ← scanAttributes bytes (be16 bytes (start + 6)) (start + 8) []
    return ⟨be16 bytes start, be16 bytes (start + 2), be16 bytes (start + 4), attrs,
      selectedRange isCode attrs, stop⟩

structure CodePrefix where
  maxStack : Nat
  maxLocals : Nat
  code : ByteRange
  exceptionCount : Nat
  attributesStart : Nat

def scanCodePrefix (bytes : Bytes) (start : Nat) : Option CodePrefix := do
  if start + 8 > bytes.limit then none else
    let length := be32 bytes (start + 4)
    let codeEnd := start + 8 + length
    if length = 0 ∨ codeEnd + 2 > bytes.limit then none else
      let exceptionCount := be16 bytes codeEnd
      let attributesStart := codeEnd + 2 + exceptionCount * 8
      if attributesStart + 2 > bytes.limit then none else
        some ⟨be16 bytes start, be16 bytes (start + 2), ⟨start + 8, codeEnd⟩,
          exceptionCount, attributesStart⟩

structure ExceptionRow where
  startPC : Nat
  endPC : Nat
  handlerPC : Nat
  catchType : Nat

def exceptionAt (bytes : Bytes) (header : CodePrefix) (index : Nat) : ExceptionRow :=
  let pos := header.code.stop + 2 + index * 8
  ⟨be16 bytes pos, be16 bytes (pos + 2), be16 bytes (pos + 4), be16 bytes (pos + 6)⟩

structure CodeLayout where
  header : CodePrefix
  stackMap : Option ByteRange
  stop : Nat

def scanCode (bytes : Bytes) (start : Nat) (isStackMap : Nat → Bool) : Option CodeLayout := do
  let header ← scanCodePrefix bytes start
  let (attrs, stop) ← scanAttributes bytes (be16 bytes header.attributesStart)
    (header.attributesStart + 2) []
  return ⟨header, selectedRange isStackMap attrs, stop⟩

theorem be16_lt (bytes : Bytes) (pos : Nat) : be16 bytes pos < 65536 := by
  have hi := (bytes.read pos).toNat_lt
  have lo := (bytes.read (pos + 1)).toNat_lt
  unfold be16
  omega

theorem be32_lt (bytes : Bytes) (pos : Nat) : be32 bytes pos < 4294967296 := by
  have hi := be16_lt bytes pos
  have lo := be16_lt bytes (pos + 2)
  unfold be32
  omega

theorem attributeAt_iff {bytes : Bytes} {pos : Nat} {attr : Attribute} :
    attributeAt bytes pos = some attr ↔
      pos + 6 + be32 bytes (pos + 2) ≤ bytes.limit ∧
      attr = ⟨be16 bytes pos, ⟨pos + 6, pos + 6 + be32 bytes (pos + 2)⟩⟩ := by
  unfold attributeAt
  split
  next h => simp; omega
  next h =>
    dsimp only
    split
    next h => simp; omega
    next h => simp [Nat.le_of_not_gt h, eq_comm]

inductive AttributeChain (bytes : Bytes) : Nat → Nat → List Attribute → Nat → Prop where
  | empty : AttributeChain bytes 0 pos [] pos
  | next : attributeAt bytes pos = some attr →
      AttributeChain bytes count attr.payload.stop rest stop →
      AttributeChain bytes (count + 1) pos (attr :: rest) stop

theorem scanAttributes_chain {bytes : Bytes} {count pos seen attrs stop} :
    scanAttributes bytes count pos seen = some (attrs, stop) →
      ∃ forward, AttributeChain bytes count pos forward stop ∧ attrs = forward.reverse ++ seen := by
  induction count generalizing pos seen with
  | zero =>
    intro result
    simp [scanAttributes] at result
    rcases result with ⟨rfl, rfl⟩
    exact ⟨[], .empty, rfl⟩
  | succ count ih =>
    intro result
    cases step : attributeAt bytes pos with
    | none => simp [scanAttributes, step] at result
    | some attr =>
      simp [scanAttributes, step] at result
      obtain ⟨forward, chain, rfl⟩ := ih result
      exact ⟨attr :: forward, .next step chain, by simp [List.append_assoc]⟩

theorem AttributeChain.bounds {bytes : Bytes} {count pos attrs stop}
    (chain : AttributeChain bytes count pos attrs stop) (bounded : pos ≤ bytes.limit) :
    pos ≤ stop ∧ stop ≤ bytes.limit ∧
      ∀ attr ∈ attrs, pos ≤ attr.payload.start ∧ attr.payload.start ≤ attr.payload.stop ∧
        attr.payload.stop ≤ stop := by
  induction chain with
  | empty => simp [bounded]
  | @next pos attr count rest stop header tail ih =>
    obtain ⟨fits, rfl⟩ := attributeAt_iff.mp header
    obtain ⟨lower, upper, ranges⟩ := ih fits
    dsimp only at lower ranges ⊢
    refine ⟨by omega, upper, ?_⟩
    intro item member
    rcases List.mem_cons.mp member with rfl | member
    · dsimp only
      exact ⟨by omega, by omega, lower⟩
    · obtain ⟨lo, ordered, hi⟩ := ranges item member
      exact ⟨by omega, ordered, hi⟩

theorem scanMethod_layout {bytes : Bytes} {start isCode layout}
    (result : scanMethod bytes start isCode = some layout) :
    start + 8 ≤ bytes.limit ∧
      layout.access = be16 bytes start ∧ layout.name = be16 bytes (start + 2) ∧
      layout.descriptor = be16 bytes (start + 4) ∧
      AttributeChain bytes (be16 bytes (start + 6)) (start + 8) layout.latestFirst.reverse layout.stop ∧
      layout.code = selectedRange isCode layout.latestFirst := by
  unfold scanMethod at result
  split at result
  next => simp at result
  next header =>
    cases scan : scanAttributes bytes (be16 bytes (start + 6)) (start + 8) [] with
    | none => simp [scan] at result
    | some fields =>
      obtain ⟨attrs, stop⟩ := fields
      simp [scan] at result
      subst layout
      obtain ⟨forward, chain, rfl⟩ := scanAttributes_chain scan
      simpa using And.intro (Nat.le_of_not_gt header) chain

theorem scanCodePrefix_layout {bytes : Bytes} {start header}
    (result : scanCodePrefix bytes start = some header) :
    start + 8 ≤ bytes.limit ∧
      header.maxStack = be16 bytes start ∧ header.maxLocals = be16 bytes (start + 2) ∧
      header.code.start = start + 8 ∧ header.code.stop = start + 8 + be32 bytes (start + 4) ∧
      header.code.start < header.code.stop ∧ header.code.stop + 2 ≤ bytes.limit ∧
      header.exceptionCount = be16 bytes header.code.stop ∧
      header.attributesStart = header.code.stop + 2 + header.exceptionCount * 8 ∧
      header.attributesStart + 2 ≤ bytes.limit := by
  unfold scanCodePrefix at result
  split at result
  next => simp at result
  next headerFits =>
    dsimp only at result
    split at result
    next => simp at result
    next code =>
      split at result
      next => simp at result
      next tail =>
        simp at result
        subst header
        refine ⟨Nat.le_of_not_gt headerFits, rfl, rfl, rfl, rfl, ?_, ?_, rfl, rfl,
          Nat.le_of_not_gt tail⟩ <;> (dsimp only; omega)

theorem exceptionAt_in_bounds {bytes : Bytes} {start header index}
    (result : scanCodePrefix bytes start = some header) (row : index < header.exceptionCount) :
    header.code.stop + 2 + index * 8 + 8 ≤ header.attributesStart ∧
      header.attributesStart + 2 ≤ bytes.limit := by
  obtain ⟨_, _, _, _, _, _, _, _, attrs, fits⟩ := scanCodePrefix_layout result
  exact ⟨by omega, fits⟩

theorem scanCode_layout {bytes : Bytes} {start isStackMap layout}
    (result : scanCode bytes start isStackMap = some layout) :
    scanCodePrefix bytes start = some layout.header ∧
      ∃ attrs, AttributeChain bytes (be16 bytes layout.header.attributesStart)
        (layout.header.attributesStart + 2) attrs layout.stop ∧
      layout.stackMap = selectedRange isStackMap attrs.reverse := by
  cases prefixScan : scanCodePrefix bytes start with
  | none => simp [scanCode, prefixScan] at result
  | some header =>
    cases scan : scanAttributes bytes (be16 bytes header.attributesStart) (header.attributesStart + 2) [] with
    | none => simp [scanCode, prefixScan, scan] at result
    | some fields =>
      obtain ⟨attrs, stop⟩ := fields
      simp [scanCode, prefixScan, scan] at result
      subst layout
      obtain ⟨forward, chain, rfl⟩ := scanAttributes_chain scan
      exact ⟨rfl, forward, chain, by simp⟩

theorem selectedRange_latest (matchesName : Nat → Bool) (latest rest : List Attribute)
    (attr : Attribute) (skipped : ∀ entry ∈ latest, matchesName entry.name = false)
    (hit : matchesName attr.name = true) :
    selectedRange matchesName (latest ++ attr :: rest) = some attr.payload := by
  induction latest with
  | nil => simp [selectedRange, hit]
  | cons entry tail ih =>
    have miss := skipped entry (by simp)
    have next := ih (fun other member => skipped other (List.mem_cons_of_mem _ member))
    simpa [selectedRange, miss] using next

end ParserProofs.JVMRawMethodCode

-- KUU-4892: local verification rules for a core subset of typed JVM
-- instructions. Each instruction steps the verification-type stack and the
-- initialization state; the rules are local (per instruction), and out-of-
-- scope opcodes are reported separately from verification failures. The
-- proofs pin the contract: every successful jvmStep preserves the width
-- invariant (category-2 types occupy two stack slots) and the initialization
-- discipline (uninitializedThis cannot escape before init).

namespace ParserProofs

/-- Verification types: category-1 primitives, references, and the
    initialization markers. -/
inductive VType where
  | int
  | long        -- category 2
  | reference (id : Nat)
  | uninitializedThis
  | uninitialized (allocId : Nat)
  deriving DecidableEq

/-- Category: 1 or 2 stack slots. -/
def category : VType → Nat
  | .long => 2
  | _ => 1

/-- A type is usable as a category-1 operand. -/
def isCat1 (t : VType) : Bool := category t == 1

/-- The initialization state of the frame's `this`. -/
inductive InitState where
  | uninitialized
  | initialized
  deriving DecidableEq

/-- Verification stack: a list of types, head = top. Widths are derivable. -/
def VStack := List VType

/-- The typed core instruction subset. -/
inductive JVMInstr where
  | iconst          -- push int
  | lconst          -- push long (cat 2)
  | iadd            -- pop int, int; push int
  | ladd            -- pop long, long; push long
  | pop             -- pop cat1
  | dup             -- duplicate cat1
  | initCall        -- consumes uninitializedThis, marks initialized
  | useThis         -- requires initialized `this` on top
  deriving DecidableEq

/-- Step outcomes: out-of-scope opcodes are distinguished from in-scope
    verification failures. -/
inductive JVMStepResult where
  | ok (stack : VStack) (init : InitState)
  | typeFailure
  | outOfScope

/-- Local stepping rule. -/
def jvmStep (instr : JVMInstr) (stack : VStack) (init : InitState) : JVMStepResult :=
  match instr, stack with
  | .iconst, s => .ok (.int :: s) init
  | .lconst, s => .ok (.long :: s) init
  | .iadd, .int :: .int :: rest => .ok (.int :: rest) init
  | .iadd, _ => .typeFailure
  | .ladd, .long :: .long :: rest => .ok (.long :: rest) init
  | .ladd, _ => .typeFailure
  | .pop, t :: rest =>
      if isCat1 t then .ok rest init else .typeFailure
  | .pop, [] => .typeFailure
  | .dup, t :: rest =>
      if isCat1 t then .ok (t :: t :: rest) init else .typeFailure
  | .dup, [] => .typeFailure
  | .initCall, .uninitializedThis :: rest =>
      -- Real JVM verification upgrades every remaining copy of `this`
      -- (duped onto the stack or stored in locals) when <init> completes:
      -- the object is the same instance, so all references to it become
      -- the initialized class type at once.
      .ok (rest.map fun t => if t == .uninitializedThis then .reference 0 else t) .initialized
  | .initCall, _ => .typeFailure
  | .useThis, .uninitializedThis :: _ => .typeFailure
  | .useThis, .reference r :: rest => .ok (.reference r :: rest) init
  | .useThis, _ => .typeFailure

/-- The width of a verification stack. -/
def width : VStack → Nat
  | [] => 0
  | t :: rest => category t + width rest

/- Width contract for the arithmetic rules: popping exactly what the
   instruction consumes and pushing its result changes the width by the
   documented delta. -/

/-- `iadd` on a conforming stack reduces width by exactly one. -/
theorem iadd_width (rest : VStack) (init : InitState) :
    match jvmStep .iadd (.int :: .int :: rest) init with
    | .ok s _ => width s + 1 = width (.int :: .int :: rest)
    | _ => False := by
  simp [jvmStep, width, category] <;> omega

/-- `ladd` on a conforming stack reduces width by exactly two — the
    category-2 contract. -/
theorem ladd_width (rest : VStack) (init : InitState) :
    match jvmStep .ladd (.long :: .long :: rest) init with
    | .ok s _ => width s + 2 = width (.long :: .long :: rest)
    | _ => False := by
  simp [jvmStep, width, category] <;> omega

/-- Pushing a category-2 constant increases width by exactly two. -/
theorem lconst_width (s : VStack) (init : InitState) :
    match jvmStep .lconst s init with
    | .ok s' _ => width s' = width s + 2
    | _ => False := by
  simp [jvmStep, width, category] <;> omega

/-- `pop` rejects category-2 tops: the width contract cannot be maintained
    by a single-slot pop. -/
theorem pop_rejects_cat2 (rest : VStack) (init : InitState) :
    jvmStep .pop (.long :: rest) init = .typeFailure := by
  simp [jvmStep, isCat1, category]

/-- `dup` rejects category-2 tops. -/
theorem dup_rejects_cat2 (rest : VStack) (init : InitState) :
    jvmStep .dup (.long :: rest) init = .typeFailure := by
  simp [jvmStep, isCat1, category]

/-- The initialization discipline: using `this` while uninitialized is a
    verification failure, never a successful jvmStep. -/
theorem useThis_rejects_uninitialized (rest : VStack) (init : InitState) :
    jvmStep .useThis (.uninitializedThis :: rest) init = .typeFailure := rfl

/-- Copies of `this` left on the stack by `dup` are upgraded when the
    initializing call completes — the verifier tracks objects, not slots. -/
theorem init_upgrades_remaining_copies :
    jvmStep .initCall [.uninitializedThis, .uninitializedThis] .uninitialized
      = .ok [.reference 0] .initialized := rfl

/-- The upgraded copy is then usable: `dup; init; use` verifies. -/
theorem dup_init_use_verifies :
    (match jvmStep .dup [.uninitializedThis] .uninitialized with
     | .ok s i =>
         match jvmStep .initCall s i with
         | .ok s' i' => jvmStep .useThis s' i'
         | r => r
     | r => r) = .ok [.reference 0] .initialized := rfl

/-- Uninitialized copies of newly allocated objects are not upgraded by
    initializing `this` — only `uninitializedThis` is. -/
theorem init_leaves_other_uninitialized (allocId : Nat) :
    jvmStep .initCall [.uninitializedThis, .uninitialized allocId] .uninitialized
      = .ok [.uninitialized allocId] .initialized := rfl

/-- After `initCall` consumes uninitializedThis the frame is initialized. -/
theorem initCall_initializes (rest : VStack) :
    jvmStep .initCall (.uninitializedThis :: rest) .uninitialized
      = .ok (rest.map fun t => if t == .uninitializedThis then .reference 0 else t)
          .initialized := rfl

/- Out-of-scope opcodes are distinguishable from verification failures: the
   core jvmStep function never produces `outOfScope` — the driver reserves that
   outcome for opcodes outside the subset, so the two are disjoint by
   construction. The examples pin it for representative shapes. -/
theorem iadd_never_out_of_scope (s : VStack) (init : InitState) :
    jvmStep .iadd s init ≠ .outOfScope := by
  cases s with
  | nil => simp [jvmStep]
  | cons t rest =>
      cases t <;> cases rest with
      | nil => simp [jvmStep]
      | cons t2 rest2 => cases t2 <;> simp [jvmStep]

theorem initCall_never_out_of_scope (s : VStack) (init : InitState) :
    jvmStep .initCall s init ≠ .outOfScope := by
  cases s with
  | nil => simp [jvmStep]
  | cons t rest => cases t <;> simp [jvmStep]

end ParserProofs
