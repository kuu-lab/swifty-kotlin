set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section
namespace ParserProofs.Runtime.JVMAnnotationAttributePlan

structure Input where
  annotations : Array UInt64
  hasMetadata : UInt64

structure Result where
  visibleCount : UInt64
  invisibleCount : UInt64
  entries : Array UInt64

private def overflow : UInt64 := 0xffffffffffffffff

private def attributeCount (count : Nat) : UInt64 :=
  if count ≤ 65535 then count.toUInt64 else overflow

private def annotationEntry (offset parameterIndex : Nat) : UInt64 :=
  if parameterIndex ≤ 255 then offset.toUInt64 else overflow

private theorem countOverflow (count : Nat) (h : 65535 < count) :
    attributeCount count = overflow := by
  simp [attributeCount, Nat.not_le.mpr h]

private theorem indexOverflow (offset parameterIndex : Nat) (h : 255 < parameterIndex) :
    annotationEntry offset parameterIndex = overflow := by
  simp [annotationEntry, Nat.not_le.mpr h]

/- Input words store visibility in bit 0 and the type parameter index in the remaining bits.
   Output entries are visible first, then invisible. A count of overflow has no entries.
   Entry tags overflow and overflow - 1 represent an invalid parameter index and metadata. -/
-- @describe word ParserProofs.Runtime.JVMAnnotationAttributePlan.run
def run (input : Input) : Result := Id.run do
  let mut visible : Array UInt64 := if input.hasMetadata == 0 then #[] else #[overflow - 1]
  let mut invisible : Array UInt64 := #[]
  for offset in [:input.annotations.size] do
    let word := input.annotations.getD offset 0
    let entry := annotationEntry offset (word >>> 1).toNat
    if word &&& 1 == 1 then
      visible := visible.push entry
    else
      invisible := invisible.push entry
  let visibleCount := attributeCount visible.size
  let invisibleCount := attributeCount invisible.size
  let visibleEntries := if visibleCount == overflow then #[] else visible
  let invisibleEntries := if invisibleCount == overflow then #[] else invisible
  return ⟨visibleCount, invisibleCount, visibleEntries ++ invisibleEntries⟩

end ParserProofs.Runtime.JVMAnnotationAttributePlan
end

section
/-
Eligibility and emission action for implicit JVM member properties.
-/
namespace ParserProofs.Runtime.JVMImplicitPropertyAction

structure Input where
  propertyTag : UInt8
  javaClassDeclaration : UInt8
  receiverIsText : Bool
  receiverIsChar : Bool
  receiverIsArray : Bool
  receiverIsMap : Bool
  receiverIsCollection : Bool

structure Result where
  decision : UInt8
  deriving DecidableEq

-- @describe scalar ParserProofs.Runtime.JVMImplicitPropertyAction.run
def run (input : Input) : Result :=
  match input.propertyTag with
  | 1 => if input.javaClassDeclaration != 2 then ⟨1⟩ else ⟨0⟩
  | 2 => if input.receiverIsText then ⟨2⟩ else ⟨0⟩
  | 3 => if input.receiverIsChar then ⟨3⟩ else ⟨0⟩
  | 4 =>
      if input.receiverIsArray then ⟨4⟩
      else if input.receiverIsMap then ⟨5⟩
      else if input.receiverIsCollection then ⟨6⟩
      else ⟨0⟩
  | _ => ⟨0⟩

theorem canonical_or_unknown_java_class_is_rewritten :
    run ⟨1, 0, false, false, false, false, false⟩ = ⟨1⟩ ∧
    run ⟨1, 1, false, false, false, false, false⟩ = ⟨1⟩ := by decide

theorem unrelated_java_class_declaration_is_preserved :
    run ⟨1, 2, false, false, false, false, false⟩ = ⟨0⟩ := by decide

theorem size_prefers_array_then_map_then_collection :
    run ⟨4, 0, false, false, true, true, true⟩ = ⟨4⟩ ∧
    run ⟨4, 0, false, false, false, true, true⟩ = ⟨5⟩ ∧
    run ⟨4, 0, false, false, false, false, true⟩ = ⟨6⟩ := by decide

end ParserProofs.Runtime.JVMImplicitPropertyAction
end

section
/-
Receiver precedence for implicit JVM member-property lowering.
-/
namespace ParserProofs.Runtime.JVMImplicitReceiverSelection

structure Input where
  localShadow : Bool
  specialJavaClass : Bool
  specialReceiverAvailable : Bool
  memberNameMatches : Bool
  contextualReceiverAvailable : Bool
  extensionReceiverAvailable : Bool
  thisReceiverAvailable : Bool

structure Result where
  decision : UInt8
  deriving DecidableEq

-- @describe scalar ParserProofs.Runtime.JVMImplicitReceiverSelection.run
def run (input : Input) : Result :=
  if input.localShadow then ⟨0⟩
  else if input.specialJavaClass && input.specialReceiverAvailable then ⟨1⟩
  else if !input.memberNameMatches then ⟨0⟩
  else if input.contextualReceiverAvailable then ⟨2⟩
  else if input.extensionReceiverAvailable then ⟨3⟩
  else if input.thisReceiverAvailable then ⟨4⟩
  else ⟨5⟩

theorem local_shadow_blocks_special_java_class :
    run ⟨true, true, true, true, true, true, true⟩ = ⟨0⟩ := by decide

theorem contextual_precedes_extension_and_this :
    run ⟨false, false, false, true, true, true, true⟩ = ⟨2⟩ := by decide

theorem extension_precedes_this :
    run ⟨false, false, false, true, false, true, true⟩ = ⟨3⟩ := by decide

theorem this_is_last_fallback :
    run ⟨false, false, false, true, false, false, true⟩ = ⟨4⟩ := by decide

theorem matching_member_without_receiver_is_reported :
    run ⟨false, false, false, true, false, false, false⟩ = ⟨5⟩ := by decide

end ParserProofs.Runtime.JVMImplicitReceiverSelection
end

section
namespace ParserProofs.Runtime.JVMInlineBodyDeferral

structure Input where
  tokenKinds : ByteArray
  statementGroupCount : Nat

structure Result where
  eligible : Bool

-- Raw statement token tags: class, interface, object, typealias, super, and contract identifier.
def excludesDeferral : UInt8 → Bool
  | 1 | 2 | 3 | 4 | 5 | 6 => true
  | _ => false

-- @describe word ParserProofs.Runtime.JVMInlineBodyDeferral.run
def run (input : Input) : Result :=
  ⟨decide (1 < input.statementGroupCount) && !input.tokenKinds.data.any excludesDeferral⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = true ↔
      1 < input.statementGroupCount ∧ input.tokenKinds.data.any excludesDeferral = false := by
  simp [run]

end ParserProofs.Runtime.JVMInlineBodyDeferral
end

section
namespace ParserProofs.Runtime.JVMInlineBodyHeader

structure Input where
  isInline : Bool
  hasAnnotations : Bool
  hasContextReceivers : Bool
  hasDefaultArgument : Bool
  hasDirectAssignment : Bool

structure Result where
  eligible : Bool

-- @describe scalar ParserProofs.Runtime.JVMInlineBodyHeader.run
def run (input : Input) : Result :=
  ⟨input.isInline && !input.hasAnnotations &&
      !input.hasContextReceivers && !input.hasDefaultArgument &&
      !input.hasDirectAssignment⟩

theorem eligible_iff (input : Input) :
    (run input).eligible = true ↔
      input.isInline = true ∧ input.hasAnnotations = false ∧ input.hasContextReceivers = false ∧
      input.hasDefaultArgument = false ∧ input.hasDirectAssignment = false := by
  cases input with
  | mk i a c d da =>
    cases i <;> cases a <;> cases c <;> cases d <;> cases da <;> decide

end ParserProofs.Runtime.JVMInlineBodyHeader
end

section
namespace ParserProofs.Runtime.JVMLocalFunctionCapture

structure CaptureInput where
  hasLocal : Bool
  hasLocalSymbol : Bool
  receiverCount : UInt64
  hasExtensionReceiver : Bool
  hasReifiedClass : Bool
  hasReifiedNullable : Bool
  hasReifiedMutableKind : Bool

structure CaptureResult where
  localLookup : UInt8
  sources : Array UInt64

inductive Source where
  | cell | localValue | extensionReceiver | reifiedClass | reifiedNullable | reifiedMutableKind
  | contextualReceiver (index : Nat)

private def Source.encode : Source → UInt64
  | .cell => 0
  | .localValue => 1
  | .extensionReceiver => 2
  | .reifiedClass => 3
  | .reifiedNullable => 4
  | .reifiedMutableKind => 5
  | .contextualReceiver index => 6 + index.toUInt64

private def reifiedSource (input : CaptureInput) : Option Source :=
  if input.hasReifiedClass then some .reifiedClass
  else if input.hasReifiedNullable then some .reifiedNullable
  else if input.hasReifiedMutableKind then some .reifiedMutableKind
  else none

-- @describe word ParserProofs.Runtime.JVMLocalFunctionCapture.run
def run (input : CaptureInput) : CaptureResult :=
  if input.hasLocal then
    ⟨if input.hasLocalSymbol then 2 else 1, #[Source.cell.encode, Source.localValue.encode]⟩
  else
    let contextual := (Array.range input.receiverCount.toNat).map (fun index => (Source.contextualReceiver index).encode)
    let withExtension :=
      if input.hasExtensionReceiver then contextual.push Source.extensionReceiver.encode else contextual
    let sources := match reifiedSource input with
      | some source => withExtension.push source.encode
      | none => withExtension
    ⟨0, sources⟩

theorem local_shadows_all_other_sources (input : CaptureInput) (h : input.hasLocal = true) :
    run input = ⟨if input.hasLocalSymbol then 2 else 1, #[0, 1]⟩ := by
  simp [run, h, Source.encode]

theorem receiver_order_before_class_token (input : CaptureInput)
    (hLocal : input.hasLocal = false) (hExt : input.hasExtensionReceiver = true)
    (hClass : input.hasReifiedClass = true) :
    (run input).sources =
      (((Array.range input.receiverCount.toNat).map (fun i => 6 + i.toUInt64)).push 2).push 3 := by
  simp [run, hLocal, hExt, reifiedSource, hClass, Source.encode]

theorem nullable_token_before_mutable_kind (input : CaptureInput)
    (hClass : input.hasReifiedClass = false) (hNullable : input.hasReifiedNullable = true) :
    reifiedSource input = some .reifiedNullable := by
  simp [reifiedSource, hClass, hNullable]

end ParserProofs.Runtime.JVMLocalFunctionCapture
end

section
namespace ParserProofs.Runtime.JVMScalarDivision

structure Input where
  operation : UInt8
  receiver : UInt8
  argument : UInt8
  argumentCount : UInt64
  isSpread : Bool
  label : UInt8
  declaration : UInt8
  nameCount : UInt64
  isKotlinPackage : Bool
  member : UInt8
  owner : UInt8

structure Result where
  plan : UInt8

private def isSigned (carrier : UInt8) : Bool :=
  carrier == 1 || carrier == 2 || carrier == 3 || carrier == 4

private def isFloating (carrier : UInt8) : Bool :=
  carrier == 5 || carrier == 6

private def acceptsArguments (input : Input) : Bool :=
  input.argumentCount == 1 && !input.isSpread &&
    (input.label == 0 || (input.operation == 1 && input.label == 1))

private def acceptsSymbol (input : Input) : Bool :=
  input.declaration == 0 ||
    (input.declaration == 1 && input.isKotlinPackage && input.member == input.operation &&
      (input.nameCount == 2 || (input.nameCount == 3 && input.owner == input.receiver)))

-- @describe scalar ParserProofs.Runtime.JVMScalarDivision.run
def run (input : Input) : Result :=
  if !acceptsArguments input || !acceptsSymbol input then ⟨0⟩
  else if (input.operation == 1 || input.operation == 2) &&
      isSigned input.receiver && isSigned input.argument then ⟨1⟩
  else if input.operation == 2 && isFloating input.receiver && isFloating input.argument then ⟨2⟩
  else ⟨0⟩

theorem user_declaration_rejected (input : Input) (h : input.declaration = 2) :
    (run input).plan = 0 := by
  simp [run, acceptsSymbol, h]

theorem missing_symbol_rejected (input : Input) (h : input.declaration = 3) :
    (run input).plan = 0 := by
  simp [run, acceptsSymbol, h]

theorem different_primitive_owner_rejected (input : Input)
    (hDeclaration : input.declaration = 1) (hCount : input.nameCount = 3)
    (hOwner : input.owner ≠ input.receiver) : (run input).plan = 0 := by
  simp [run, acceptsSymbol, hDeclaration, hCount, hOwner]

theorem floor_div_accepts_named_other (input : Input)
    (hOperation : input.operation = 1) (hCount : input.argumentCount = 1)
    (hSpread : input.isSpread = false) (hLabel : input.label = 1)
    (hSymbol : acceptsSymbol input = true)
    (hReceiver : isSigned input.receiver = true) (hArgument : isSigned input.argument = true) :
    (run input).plan = 1 := by
  simp [run, acceptsArguments, hOperation, hCount, hSpread, hLabel, hSymbol, hReceiver, hArgument]

theorem mod_rejects_named_arguments (input : Input)
    (hOperation : input.operation = 2) (hLabel : input.label ≠ 0) : (run input).plan = 0 := by
  simp [run, acceptsArguments, hOperation, hLabel]

theorem floor_div_has_no_floating_plan (input : Input) (h : input.operation = 1) :
    (run input).plan ≠ 2 := by
  simp only [run, h]
  split
  · decide
  · split
    · decide
    · simp

theorem floating_mod_ready (input : Input)
    (hOperation : input.operation = 2)
    (hArgs : acceptsArguments input = true) (hSymbol : acceptsSymbol input = true)
    (hReceiver : isFloating input.receiver = true) (hArgument : isFloating input.argument = true) :
    (run input).plan = 2 := by
  have notSigned (carrier : UInt8) (hf : isFloating carrier = true) : isSigned carrier = false := by
    simp only [isFloating, Bool.or_eq_true, beq_iff_eq] at hf
    rcases hf with h | h <;> simp [isSigned, h]
  simp [run, hOperation, hArgs, hSymbol, notSigned _ hReceiver, hReceiver, hArgument]

end ParserProofs.Runtime.JVMScalarDivision
end

section
namespace ParserProofs.Runtime.JVMSerializerDefaults

structure Input where
  typeTag : UInt8
  nullability : UInt8
  literalTag : UInt8
  negated : Bool
  bits : UInt64

structure Result where
  kind : UInt8
  nullable : Bool
  defaultTag : UInt8
  bits : UInt64
  deriving DecidableEq

private inductive Kind where
  | boolean | byte | short | char | int | long | float | double | string

private def decodeType : UInt8 → Option Kind
  | 1 => some .boolean
  | 2 => some .char
  | 3 => some .int
  | 4 => some .long
  | 5 => some .float
  | 6 => some .double
  | 11 => some .byte
  | 12 => some .short
  | 13 => some .string
  | _ => none

private def Kind.tag : Kind → UInt8
  | .boolean => 1
  | .byte => 2
  | .short => 3
  | .char => 4
  | .int => 5
  | .long => 6
  | .float => 7
  | .double => 8
  | .string => 9

private def fitsInt32 (bits : UInt64) : Bool :=
  bits ≤ 0x7fffffff || bits ≥ 0xffffffff80000000

private def defaultValue (kind : Kind) (nullable : Bool) (input : Input) : Option (UInt8 × UInt64) :=
  let bits := input.bits
  let signedBits := if input.negated then 0 - bits else bits
  match kind, input.literalTag, input.negated with
  | _, 0, false => some (0, 0)
  | _, 11, false => if nullable then some (11, 0) else none
  | .boolean, 1, false => some (1, bits)
  | .char, 4, false => if bits ≤ 0x7fffffff then some (5, bits) else none
  | .byte, 5, _ | .short, 5, _ | .int, 5, _ =>
    if fitsInt32 signedBits then some (5, signedBits) else none
  | .long, 5, _ | .long, 6, _ => some (6, signedBits)
  | .float, 7, false => some (7, bits)
  | .float, 7, true => some (7, bits ^^^ 0x80000000)
  | .double, 8, false => some (8, bits)
  | .double, 8, true => some (8, bits ^^^ 0x8000000000000000)
  | .string, 9, false => some (9, bits)
  | _, _, _ => none

-- @describe word ParserProofs.Runtime.JVMSerializerDefaults.run
def run (input : Input) : Result :=
  if input.nullability > 1 then ⟨0, false, 0, 0⟩
  else
    match decodeType input.typeTag with
    | none => ⟨0, false, 0, 0⟩
    | some kind =>
      let nullable := input.nullability == 1
      match defaultValue kind nullable input with
      | none => ⟨0, false, 0, 0⟩
      | some (tag, bits) => ⟨kind.tag, nullable, tag, bits⟩

theorem rejectsPlatformType (typeTag literalTag : UInt8) (negated : Bool) (bits : UInt64) :
    run ⟨typeTag, 2, literalTag, negated, bits⟩ = ⟨0, false, 0, 0⟩ := by rfl

end ParserProofs.Runtime.JVMSerializerDefaults
end

section
namespace ParserProofs.Runtime.JVMTailrecCandidate

structure Input where
  isSelfCall : Bool
  isExtension : Bool
  isSafeCall : Bool
  isMemberCall : Bool
  hasMethod : Bool
  receiverIsThis : Bool
  receiverBindingMatches : Bool

structure Result where
  eligible : Bool

def eligible (isSelfCall isExtension isSafeCall isMemberCall hasMethod
    receiverIsThis receiverBindingMatches : Bool) : Bool :=
  isSelfCall && (!isSafeCall || isExtension) &&
    (!(isMemberCall && hasMethod && !isExtension) || (receiverIsThis && receiverBindingMatches))

-- @describe scalar ParserProofs.Runtime.JVMTailrecCandidate.run
def run (input : Input) : Result :=
  ⟨eligible input.isSelfCall input.isExtension input.isSafeCall
      input.isMemberCall input.hasMethod input.receiverIsThis
      input.receiverBindingMatches⟩

theorem eligible_eq_ordered_checks (self extensionCall safe member method thisRef matching : Bool) :
    eligible self extensionCall safe member method thisRef matching =
      (if !self then false
       else if safe && !extensionCall then false
       else if member && method && !extensionCall then
         if !thisRef then false else matching
       else true) := by
  cases self <;> cases extensionCall <;> cases safe <;> cases member <;>
    cases method <;> cases thisRef <;> cases matching <;> rfl

end ParserProofs.Runtime.JVMTailrecCandidate
end

section
namespace ParserProofs.Runtime.JVMTailrecDefaults

structure Input where
  hasOmittedArguments : Bool
  hasBinding : Bool
  ownerMatches : Bool

structure Result where
  eligible : Bool

def eligible (hasOmittedArguments hasBinding ownerMatches : Bool) : Bool :=
  !(hasOmittedArguments && hasBinding && !ownerMatches)

-- @describe scalar ParserProofs.Runtime.JVMTailrecDefaults.run
def run (input : Input) : Result :=
  ⟨eligible input.hasOmittedArguments input.hasBinding input.ownerMatches⟩

theorem rejects_iff_inherited_omission (omitted binding matching : Bool) :
    eligible omitted binding matching = false ↔
      omitted = true ∧ binding = true ∧ matching = false := by
  cases omitted <;> cases binding <;> cases matching <;> decide

end ParserProofs.Runtime.JVMTailrecDefaults
end
end

section
namespace ParserProofs.Runtime.JVMDataClassPropertyPlan

inductive Equality where
  | ordinary | floatingCompare

inductive Hashing where
  | object | objectArray | primitiveArray | primitiveWrapper | unsignedWrapper

structure Input where
  descriptorHead : UInt8
  descriptorNext : UInt8
  isUnsigned : UInt8

structure Result where
  equality : UInt8
  hashing : UInt8

private def equalityFor (head : Char) : Equality :=
  if head == 'F' || head == 'D' then .floatingCompare else .ordinary

private def hashingFor (head next : Char) (isUnsigned : Bool) : Hashing :=
  if head == '[' then
    if next == 'L' || next == '[' then .objectArray else .primitiveArray
  else if head == 'L' || head == 'V' then .object
  else if isUnsigned then .unsignedWrapper else .primitiveWrapper

private def Equality.tag : Equality → UInt8
  | .ordinary => 0
  | .floatingCompare => 1

private def Hashing.tag : Hashing → UInt8
  | .object => 0
  | .objectArray => 1
  | .primitiveArray => 2
  | .primitiveWrapper => 3
  | .unsignedWrapper => 4

-- @describe scalar ParserProofs.Runtime.JVMDataClassPropertyPlan.run
def run (input : Input) : Result :=
  let head := Char.ofNat input.descriptorHead.toNat
  let next := Char.ofNat input.descriptorNext.toNat
  ⟨(equalityFor head).tag, (hashingFor head next (input.isUnsigned != 0)).tag⟩

theorem floatingEquality (head : Char) :
    equalityFor head = .floatingCompare ↔ head = 'F' ∨ head = 'D' := by
  by_cases float : head = 'F' <;> by_cases double : head = 'D' <;>
    simp [equalityFor, float, double]

theorem arrayHashingIgnoresUnsigned (next : Char) (isUnsigned : Bool) :
    hashingFor '[' next isUnsigned = hashingFor '[' next false := by
  simp [hashingFor]

theorem arrayUsesObjectOverload (next : Char) (isUnsigned : Bool) :
    hashingFor '[' next isUnsigned = .objectArray ↔ next = 'L' ∨ next = '[' := by
  by_cases reference : next = 'L' <;> by_cases nested : next = '[' <;>
    simp [hashingFor, reference, nested]

theorem boxedHashing (next : Char) (isUnsigned : Bool) :
    hashingFor 'L' next isUnsigned = .object := rfl

theorem unboxedHashing (head next : Char) (isUnsigned : Bool)
    (array : head ≠ '[') (reference : head ≠ 'L') (void : head ≠ 'V') :
    hashingFor head next isUnsigned = (if isUnsigned then .unsignedWrapper else .primitiveWrapper) := by
  simp [hashingFor, array, reference, void]

end ParserProofs.Runtime.JVMDataClassPropertyPlan
end

section
namespace ParserProofs.Runtime.JVMArrayOpcode

inductive ArrayOpcodeCarrier where
  | int | long | float | double | reference | byteOrBoolean | char | short
  deriving DecidableEq

structure Input where
  carrier : ArrayOpcodeCarrier
  store : Bool

structure Result where
  opcode : UInt8

private def loadOpcode : ArrayOpcodeCarrier → UInt8
  | .int => 0x2e
  | .long => 0x2f
  | .float => 0x30
  | .double => 0x31
  | .reference => 0x32
  | .byteOrBoolean => 0x33
  | .char => 0x34
  | .short => 0x35

-- @describe scalar ParserProofs.Runtime.JVMArrayOpcode.run
def run (input : Input) : Result :=
  ⟨loadOpcode input.carrier + if input.store then 0x21 else 0⟩

theorem store_offset (carrier : ArrayOpcodeCarrier) :
    (run ⟨carrier, true⟩).opcode = (run ⟨carrier, false⟩).opcode + 0x21 := by
  simp [run]

end ParserProofs.Runtime.JVMArrayOpcode

namespace ParserProofs.Runtime.JVMBinaryEmission

inductive BinaryOperation where
  | add | subtract | multiply | divide | modulo | equal | notEqual | lessThan
  | lessOrEqual | greaterThan | greaterOrEqual | bitwiseAnd | bitwiseOr | bitwiseXor
  | shl | shr | ushr | other
  deriving BEq, DecidableEq

inductive StackCarrier where
  | int | long | float | double | boolean | other
  deriving BEq, DecidableEq

inductive Emission where
  | opcode | divideUnsigned | remainderUnsigned | referenceEquality | numericComparison | unsupported
  deriving DecidableEq

structure Input where
  operation : BinaryOperation
  carrier : StackCarrier
  unsignedWord : Bool
  unsignedShift : Bool
  referenceLike : Bool

structure Result where
  emission : Emission
  opcode : UInt8
  comparisonPrelude : Option UInt8
  compareUnsigned : Bool
  negateEquality : Bool

private def bitwiseBase (input : Input) : Option UInt8 :=
  match input.operation with
  | .bitwiseAnd => some 0x7e
  | .bitwiseOr => some 0x80
  | .bitwiseXor => some 0x82
  | .shl => some 0x78
  | .shr => some (if input.unsignedShift then 0x7c else 0x7a)
  | .ushr => some 0x7c
  | _ => none

private def arithmeticBase : BinaryOperation → Option UInt8
  | .add => some 0x60
  | .subtract => some 0x64
  | .multiply => some 0x68
  | .divide => some 0x6c
  | .modulo => some 0x70
  | _ => none

private def offset : StackCarrier → UInt8
  | .int => 0
  | .long => 1
  | .float => 2
  | _ => 3

private def comparisonOffset : BinaryOperation → Option UInt8
  | .equal => some 0
  | .notEqual => some 1
  | .lessThan => some 2
  | .greaterOrEqual => some 3
  | .greaterThan => some 4
  | .lessOrEqual => some 5
  | _ => none

private def plan (input : Input) : Result :=
  if input.unsignedWord && input.operation == .divide then ⟨.divideUnsigned, 0, none, false, false⟩
  else if input.unsignedWord && input.operation == .modulo then ⟨.remainderUnsigned, 0, none, false, false⟩
  else if let some base := bitwiseBase input then
    ⟨.opcode, base + (if input.carrier == .long then 1 else 0), none, false, false⟩
  else if let some base := arithmeticBase input.operation then
    ⟨.opcode, base + offset input.carrier, none, false, false⟩
  else if input.referenceLike then ⟨.referenceEquality, 0, none, false, input.operation == .notEqual⟩
  else if let some displacement := comparisonOffset input.operation then
    let integerPair := !input.unsignedWord && (input.carrier == .int || input.carrier == .boolean)
    let less := input.operation == .lessThan || input.operation == .lessOrEqual
    let prelude : Option UInt8 :=
      if integerPair || input.unsignedWord then none
      else match input.carrier with
      | .long => some 0x94
      | .float => some (if less then 0x96 else 0x95)
      | _ => some (if less then 0x98 else 0x97)
    ⟨.numericComparison, (if integerPair then 0x9f else 0x99) + displacement,
      prelude, input.unsignedWord, false⟩
  else ⟨.unsupported, 0, none, false, false⟩

-- @describe scalar ParserProofs.Runtime.JVMBinaryEmission.run
def run (input : Input) : Result := plan input

end ParserProofs.Runtime.JVMBinaryEmission

namespace ParserProofs.Runtime.JVMArrayElement

inductive ArrayElementKind where
  | notArray | unsupported | byte | short | char | int | long | float | double | boolean | nested | object
  deriving DecidableEq

structure Input where
  descriptor : ByteArray

structure Result where
  kind : ArrayElementKind

def classify (descriptor : ByteArray) : ArrayElementKind :=
  if descriptor[0]? != some 0x5b then .notArray
  else if descriptor[1]? == some 0x5b then .nested
  else if descriptor.size == 2 then
    match (descriptor[1]? : Option UInt8) with
    | some 0x42 => .byte
    | some 0x53 => .short
    | some 0x43 => .char
    | some 0x49 => .int
    | some 0x4a => .long
    | some 0x46 => .float
    | some 0x44 => .double
    | some 0x5a => .boolean
    | _ => .unsupported
  else if descriptor[1]? == some 0x4c && descriptor[descriptor.size - 1]? == some 0x3b then .object
  else .unsupported

-- @describe word ParserProofs.Runtime.JVMArrayElement.run
def run (input : Input) : Result := ⟨classify input.descriptor⟩

end ParserProofs.Runtime.JVMArrayElement
end

section
namespace ParserProofs.Runtime.JVMPropertySignature

inductive FieldSource where
  | none
  | delegateField
  | backingField
  | relocatedField
  | constant
  deriving DecidableEq

structure Input where
  hasDelegateField : UInt8
  hasBackingField : UInt8
  hasRelocatedField : UInt8
  isConst : UInt8
  hasAnnotationsMethod : UInt8
  hasGetter : UInt8
  hasSetterReference : UInt8

structure Result where
  fieldSource : UInt8
  emitAnnotationsMethod : UInt8
  emitGetter : UInt8
  emitSetter : UInt8

def selectField (input : Input) : FieldSource :=
  if input.hasDelegateField ≠ 0 then .delegateField
  else if input.hasBackingField ≠ 0 then .backingField
  else if input.hasRelocatedField ≠ 0 then .relocatedField
  else if input.isConst ≠ 0 then .constant
  else .none

def FieldSource.code : FieldSource → UInt8
  | .none => 0
  | .delegateField => 1
  | .backingField => 2
  | .relocatedField => 3
  | .constant => 4

-- @describe scalar ParserProofs.Runtime.JVMPropertySignature.run
def run (input : Input) : Result :=
  ⟨(selectField input).code, input.hasAnnotationsMethod,
    if input.isConst = 0 ∧ input.hasGetter ≠ 0 then 1 else 0, input.hasSetterReference⟩

end ParserProofs.Runtime.JVMPropertySignature
end

section
namespace ParserProofs.Runtime.JVMSignatureVariables

structure ScanInput where
  -- One token per Swift Character; non-ASCII graphemes are opaque.
  tokens : ByteArray
  parameterCount : UInt64

structure ScanResult where
  valid : Bool
  -- (position, name start, name end) triples. The return position is parameterCount.
  ranges : Array UInt64
  deriving BEq, Repr

private def find (tokens : ByteArray) (start stop : Nat) (token : UInt8) : Option Nat := Id.run do
  for i in [start:stop] do
    if tokens[i]! == token then return some i
  return none

private def skipType (tokens : ByteArray) (start stop : Nat) : Option (Nat × Bool) := Id.run do
  let mut pos := start
  for i in [start:stop] do
    if tokens[i]! != '['.toUInt8 then break
    pos := i + 1
  if pos >= stop then return none
  let tag := Char.ofNat tokens[pos]!.toNat
  if tag == 'T' then
    let some last := find tokens (pos + 1) stop ';'.toUInt8 | return none
    return some (last + 1, pos == start)
  if tag == 'L' then
    let mut depth : Int := 0
    for i in [pos+1:stop] do
      match Char.ofNat tokens[i]!.toNat with
      | '<' => depth := depth + 1
      | '>' => depth := depth - 1
      | ';' => if depth == 0 then return some (i + 1, false)
      | _ => pure ()
    return none
  if "BCDFIJSZV".contains tag then return some (pos + 1, false)
  return none

-- @describe word ParserProofs.Runtime.JVMSignatureVariables.run
def run (input : ScanInput) : ScanResult := Id.run do
  let tokens := input.tokens
  if tokens.size == 0 || tokens[0]! == '<'.toUInt8 then return ⟨false, #[]⟩
  let some left := find tokens 0 tokens.size '('.toUInt8 | return ⟨false, #[]⟩
  let some right := find tokens (left + 1) tokens.size ')'.toUInt8 | return ⟨false, #[]⟩
  let count := input.parameterCount.toNat
  if count > right - left - 1 then return ⟨false, #[]⟩
  let mut pos := left + 1
  let mut ranges := #[]
  for i in [:count+1] do
    if i == count then
      if pos != right then return ⟨false, #[]⟩
      pos := right + 1
    let stop := if i == count then tokens.size else right
    let some (next, variableType) := skipType tokens pos stop | return ⟨false, #[]⟩
    if variableType then
      ranges := ((ranges.push i.toUInt64).push (pos + 1).toUInt64).push (next - 1).toUInt64
    pos := next
  return ⟨true, ranges⟩

end ParserProofs.Runtime.JVMSignatureVariables
end
