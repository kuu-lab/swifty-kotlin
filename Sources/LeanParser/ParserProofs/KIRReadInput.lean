import Init.Data.Array.BinSearch
import Init.Data.Array.QSort

set_option warningAsError true

namespace ParserProofs.KIRReadInput

structure SourceRange where
  startFile : UInt64
  startOffset : UInt64
  endFile : UInt64
  endOffset : UInt64
deriving Repr, DecidableEq

structure Parameter where
  symbol : UInt64
  type : UInt64
deriving Repr, DecidableEq

structure Value where
  tag : UInt64
  payload : UInt64
deriving Repr, DecidableEq

structure Expression where
  arenaID : Nat
  type : Option UInt64
  value : Value
deriving Repr, DecidableEq

inductive Opcode where
  | nop | beginBlock | endBlock | label | jump | jumpIfEqual | constValue | binary | unary
  | nullAssert | call | virtualCall | jumpIfNotNull | copy | storeGlobal | loadGlobal | rethrow
  | returnIfEqual | returnUnit | returnValue
deriving Repr, DecidableEq

structure Instruction where
  opcode : Opcode
  label : Option Nat
  operands : Array (Option Nat)
  attributes : Array UInt64
  location : Option SourceRange
deriving Repr, DecidableEq

structure Input where
  declaration : Nat
  symbol : UInt64
  name : UInt64
  returnType : UInt64
  flags : UInt64
  sourceRange : Option SourceRange
  parameters : Array Parameter
  expressions : Array Expression
  instructions : Array Instruction
deriving Repr, DecidableEq

structure InstructionPlan where
  branch : Option Nat
  fallthroughIndex : Option Nat
  operands : Array (Option Nat)
deriving Repr, DecidableEq

structure Plan where
  input : Input
  instructions : Array InstructionPlan
deriving Repr, DecidableEq

private def lessKey (lhs rhs : Nat × Nat) : Bool := lhs.1 < rhs.1

private def strictlyAscending (entries : Array (Nat × Nat)) : Bool := Id.run do
  for i in [1:entries.size] do
    if entries[i - 1]!.1 >= entries[i]!.1 then return false
  return true

def resolve (entries : Array (Nat × Nat)) (lookup : Nat → Option Nat) (key : Nat) :
    Option Nat :=
  match entries.binSearch (key, 0) lessKey with
  | some (_, index) => if lookup index = some key then some index else none
  | none => none

theorem resolve_preserves_reference (entries : Array (Nat × Nat)) (lookup : Nat → Option Nat)
    (key index : Nat) (found : resolve entries lookup key = some index) :
    lookup index = some key := by
  unfold resolve at found
  cases h : entries.binSearch (key, 0) lessKey with
  | none => simp [h] at found
  | some entry =>
    simp only [h] at found
    split at found
    next equal => cases found; exact equal
    next => contradiction

theorem resolved_ids_do_not_alias (entries : Array (Nat × Nat)) (lookup : Nat → Option Nat)
    (first second index : Nat) (firstFound : resolve entries lookup first = some index)
    (secondFound : resolve entries lookup second = some index) : first = second :=
  Option.some.inj ((resolve_preserves_reference entries lookup first index firstFound).symm.trans
    (resolve_preserves_reference entries lookup second index secondFound))

def labelAt (instructions : Array Instruction) (index : Nat) : Option Nat := do
  let instruction ← instructions[index]?
  if instruction.opcode = .label then instruction.label else none

def Instruction.hasFallthrough (instruction : Instruction) : Bool :=
  match instruction.opcode with
  | .jump | .rethrow | .returnUnit | .returnValue => false
  | _ => true

private def buildInstructions (input : Input) : Option (Array InstructionPlan) := do
  let expressions := input.expressions.mapIdx fun index expression => (expression.arenaID, index)
  guard (strictlyAscending expressions)
  let labels := ((input.instructions.mapIdx fun index _ =>
    (labelAt input.instructions index).map (·, index)).filterMap id).qsort lessKey
  guard (strictlyAscending labels)
  input.instructions.mapIdxM fun index instruction => do
    let operands ← instruction.operands.mapM fun operand =>
      operand.mapM (resolve expressions fun position => input.expressions[position]?.map (·.arenaID))
    let branch ← if instruction.opcode = .label then pure none
      else instruction.label.mapM (resolve labels (labelAt input.instructions))
    let next := index + 1
    let fallthroughIndex := if instruction.hasFallthrough && next < input.instructions.size
      then some next else none
    return ⟨branch, fallthroughIndex, operands⟩

def plan (input : Input) : Option Plan :=
  (buildInstructions input).map (⟨input, ·⟩)

theorem plan_preserves_input (input : Input) (output : Plan)
    (accepted : plan input = some output) : output.input = input := by
  cases h : buildInstructions input with
  | none => simp [plan, h] at accepted
  | some rows => simp [plan, h] at accepted; cases accepted; rfl

theorem instruction_ids_unique (input : Input) : (List.range input.instructions.size).Nodup :=
  List.nodup_range

end ParserProofs.KIRReadInput
