namespace ParserProofs.JVMNumericConversion

inductive Kind where
  | int | long | float | double | boolean | byte | short | char | uint | ulong | ubyte | ushort | unit
  deriving DecidableEq

inductive StackKind where
  | int | long | float | double | empty
  deriving DecidableEq

def Kind.stack : Kind → StackKind
  | .long | .ulong => .long
  | .float => .float
  | .double => .double
  | .unit => .empty
  | _ => .int

def StackKind.width : StackKind → Int
  | .long | .double => 2
  | .empty => 0
  | .int | .float => 1

inductive Opcode where
  | i2l | i2f | i2d | l2i | l2f | l2d | f2i | f2l | f2d | d2i | d2l | d2f | i2b | i2c | i2s
  deriving DecidableEq

def Opcode.byte : Opcode → UInt8
  | .i2l => 0x85 | .i2f => 0x86 | .i2d => 0x87
  | .l2i => 0x88 | .l2f => 0x89 | .l2d => 0x8A
  | .f2i => 0x8B | .f2l => 0x8C | .f2d => 0x8D
  | .d2i => 0x8E | .d2l => 0x8F | .d2f => 0x90
  | .i2b => 0x91 | .i2c => 0x92 | .i2s => 0x93

inductive Step where
  | opcode (op : Opcode)
  | mask8 | mask16 | mask32
  | uintToDouble | ulongToDouble | doubleToUInt | doubleToULong
  deriving DecidableEq

structure Plan where
  steps : List Step
  supported : Bool
  deriving DecidableEq

def narrowing : Kind → Option Opcode
  | .byte | .ubyte => some .i2b
  | .short | .ushort => some .i2s
  | .char => some .i2c
  | _ => none

def zeroExtension : Kind → List Step
  | .ubyte => [.mask8]
  | .ushort => [.mask16]
  | _ => []

def carrierOpcode : StackKind → StackKind → Option Opcode
  | .int, .long => some .i2l
  | .int, .float => some .i2f
  | .int, .double => some .i2d
  | .long, .int => some .l2i
  | .long, .float => some .l2f
  | .long, .double => some .l2d
  | .float, .int => some .f2i
  | .float, .long => some .f2l
  | .float, .double => some .f2d
  | .double, .int => some .d2i
  | .double, .long => some .d2l
  | .double, .float => some .d2f
  | _, _ => none

def isFloating (kind : Kind) : Bool := kind == .float || kind == .double

def carrierSteps (source target : Kind) : Option (List Step) :=
  if source == .boolean || target == .boolean || source == .unit || target == .unit then none
  else if (source == .uint || source == .ulong) && isFloating target then
    some ([if source == .uint then .uintToDouble else .ulongToDouble] ++
      if target == .float then [.opcode .d2f] else [])
  else if isFloating source && (target == .uint || target == .ulong) then
    some ((if source == .float then [.opcode .f2d] else []) ++
      [if target == .uint then .doubleToUInt else .doubleToULong])
  else if source.stack == target.stack then some []
  else (carrierOpcode source.stack target.stack).map fun op =>
    [.opcode op] ++ if source == .uint && target.stack == .long then [.mask32] else []

def plan (source target : Kind) : Plan :=
  if source == target then ⟨[], true⟩
  else
    match carrierSteps source target with
    | none => ⟨zeroExtension source, false⟩
    | some steps => ⟨zeroExtension source ++ steps ++ (narrowing target).toList.map Step.opcode, true⟩

def Step.effect : Step → StackKind × StackKind
  | .opcode .i2l => (.int, .long)
  | .opcode .i2f => (.int, .float)
  | .opcode .i2d | .uintToDouble => (.int, .double)
  | .opcode .l2i => (.long, .int)
  | .opcode .l2f => (.long, .float)
  | .opcode .l2d | .ulongToDouble => (.long, .double)
  | .opcode .f2i => (.float, .int)
  | .opcode .f2l => (.float, .long)
  | .opcode .f2d => (.float, .double)
  | .opcode .d2i | .doubleToUInt => (.double, .int)
  | .opcode .d2l | .doubleToULong => (.double, .long)
  | .opcode .d2f => (.double, .float)
  | .opcode .i2b | .opcode .i2c | .opcode .i2s | .mask8 | .mask16 => (.int, .int)
  | .mask32 => (.long, .long)

def runSteps : List Step → StackKind → Option StackKind
  | [], kind => some kind
  | step :: rest, kind =>
    if kind == step.effect.1 then runSteps rest step.effect.2 else none

def slotDelta (steps : List Step) : Int :=
  (steps.map fun step => step.effect.2.width - step.effect.1.width).sum

theorem supported_stack_kind_and_width (source target : Kind) :
    (plan source target).supported = true →
    runSteps (plan source target).steps source.stack = some target.stack ∧
    source.stack.width + slotDelta (plan source target).steps = target.stack.width := by
  cases source <;> cases target <;> decide

theorem identity_plan (kind : Kind) : plan kind kind = ⟨[], true⟩ := by
  cases kind <;> rfl

theorem unsupported_legacy_cases (source target : Kind) :
    (plan source target).supported = false ↔
      source ≠ target ∧ (source = .boolean ∨ target = .boolean ∨ source = .unit ∨ target = .unit) := by
  cases source <;> cases target <;> decide

theorem narrowing_suffix (source target : Kind) (op : Opcode) :
    source ≠ target → (plan source target).supported = true → narrowing target = some op →
      (plan source target).steps.getLast? = some (.opcode op) := by
  cases source <;> cases target <;> cases op <;> decide

theorem narrow_unsigned_source_prefix (source target : Kind) :
    source ≠ target → (source = .ubyte ∨ source = .ushort) →
      (plan source target).steps.head? = (zeroExtension source).head? := by
  cases source <;> cases target <;> decide

theorem unsigned_widening_helpers :
    plan .uint .float = ⟨[.uintToDouble, .opcode .d2f], true⟩ ∧
    plan .ulong .float = ⟨[.ulongToDouble, .opcode .d2f], true⟩ ∧
    plan .uint .double = ⟨[.uintToDouble], true⟩ ∧
    plan .ulong .double = ⟨[.ulongToDouble], true⟩ ∧
    plan .float .uint = ⟨[.opcode .f2d, .doubleToUInt], true⟩ ∧
    plan .float .ulong = ⟨[.opcode .f2d, .doubleToULong], true⟩ ∧
    plan .double .uint = ⟨[.doubleToUInt], true⟩ ∧
    plan .double .ulong = ⟨[.doubleToULong], true⟩ ∧
    plan .uint .long = ⟨[.opcode .i2l, .mask32], true⟩ ∧
    plan .uint .ulong = ⟨[.opcode .i2l, .mask32], true⟩ := by
  decide

theorem at_most_two_steps (source target : Kind) : (plan source target).steps.length ≤ 2 := by
  cases source <;> cases target <;> decide

end ParserProofs.JVMNumericConversion
