import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.NativeSourceLocationPlan

structure SourcePosition where
  file : UInt64
  offset : UInt64
  deriving DecidableEq, Repr

inductive PositionChoice where
  | none
  | function
  | instruction
  deriving Inhabited, DecidableEq, Repr

inductive FileChoice where
  | defaultFile
  | function
  | instruction
  deriving Inhabited, DecidableEq, Repr

structure Input where
  bodyCount : Nat
  sourceManagerAvailable : Bool
  functionRange : Option SourcePosition
  instructionRanges : Array (Option SourcePosition)
  debugFileIDs : Std.HashSet UInt64

structure InstructionPlan where
  debugPosition : PositionChoice
  localVariablePosition : PositionChoice
  runtimeStackTracePosition : PositionChoice
  localVariableFile : FileChoice
  deriving Inhabited, DecidableEq, Repr

structure Plan where
  functionPosition : PositionChoice
  functionFile : FileChoice
  instructions : Array InstructionPlan
  deriving DecidableEq, Repr

def positionsAligned (input : Input) : Bool :=
  input.instructionRanges.size == input.bodyCount

def functionPosition (input : Input) : PositionChoice :=
  if input.sourceManagerAvailable && input.functionRange.isSome then .function else .none

def debugPosition (input : Input) (index : Nat) : PositionChoice :=
  if !input.sourceManagerAvailable then .none
  else if positionsAligned input then
    match input.instructionRanges.getD index none with
    | some _ => .instruction
    | none => functionPosition input
  else
    functionPosition input

def localVariablePosition (input : Input) (index : Nat) : PositionChoice :=
  if !input.sourceManagerAvailable then .none
  else if positionsAligned input then
    match input.instructionRanges.getD index none with
    | some _ => .instruction
    | none => functionPosition input
  else
    functionPosition input

def runtimeStackTracePosition (input : Input) (index : Nat) : PositionChoice :=
  if input.sourceManagerAvailable && positionsAligned input then
    match input.instructionRanges.getD index none with
    | some _ => .instruction
    | none => .none
  else
    .none

def functionFile (input : Input) : FileChoice :=
  if input.sourceManagerAvailable then
    match input.functionRange with
    | some range => if input.debugFileIDs.contains range.file then .function else .defaultFile
    | none => .defaultFile
  else
    .defaultFile

def localVariableFile (input : Input) (index : Nat) : FileChoice :=
  if positionsAligned input then
    match input.instructionRanges.getD index none with
    | some range => if input.debugFileIDs.contains range.file then .instruction else .defaultFile
    | none => .defaultFile
  else
    .defaultFile

def planInstruction (input : Input) (index : Nat) : InstructionPlan :=
  {
    debugPosition := debugPosition input index
    localVariablePosition := localVariablePosition input index
    runtimeStackTracePosition := runtimeStackTracePosition input index
    localVariableFile := localVariableFile input index
  }

def plan (input : Input) : Plan :=
  {
    functionPosition := functionPosition input
    functionFile := functionFile input
    instructions := (Array.range input.bodyCount).map fun index => planInstruction input index
  }

theorem misaligned_debug_uses_function_position (input : Input) (index : Nat)
    (hSourceManager : input.sourceManagerAvailable = true)
    (hMisaligned : input.instructionRanges.size ≠ input.bodyCount) :
    debugPosition input index = functionPosition input := by
  simp [debugPosition, positionsAligned, hSourceManager, hMisaligned]

theorem misaligned_local_variable_uses_function_position (input : Input) (index : Nat)
    (hSourceManager : input.sourceManagerAvailable = true)
    (hMisaligned : input.instructionRanges.size ≠ input.bodyCount) :
    localVariablePosition input index = functionPosition input := by
  simp [localVariablePosition, positionsAligned, hSourceManager, hMisaligned]

theorem misaligned_stack_trace_has_no_instruction_position (input : Input) (index : Nat)
    (hMisaligned : input.instructionRanges.size ≠ input.bodyCount) :
    runtimeStackTracePosition input index = .none := by
  simp [runtimeStackTracePosition, positionsAligned, hMisaligned]

theorem misaligned_local_variable_uses_default_file (input : Input) (index : Nat)
    (hMisaligned : input.instructionRanges.size ≠ input.bodyCount) :
    localVariableFile input index = .defaultFile := by
  simp [localVariableFile, positionsAligned, hMisaligned]

theorem plan_instruction_count (input : Input) : (plan input).instructions.size = input.bodyCount := by
  simp [plan]

end ParserProofs.NativeSourceLocationPlan
