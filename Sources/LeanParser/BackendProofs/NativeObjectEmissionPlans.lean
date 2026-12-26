import Std.Data.HashSet

section

/- Original module: NativeDirectCallSymbolSelection. -/

set_option warningAsError true

namespace ParserProofs.NativeDirectCallSymbolSelection

structure Input where
  isRuntimeName : Bool
  hasValidSymbol : Bool
  symbolNameMatchesCallee : Bool
  functionLinkNameMatchesCallee : Bool
  internalLookupMatchesSymbol : Bool
  calleeHasRealTarget : Bool
  isFunctionValueInvoke : Bool
  isSequenceBuilderRuntimeCall : Bool
deriving Repr, DecidableEq, BEq

structure Result where
  calleeNamesSymbol : Bool
  normalizedSymbol : Bool
deriving Repr, DecidableEq, BEq

def calleeNamesSymbol (input : Input) : Bool :=
  if input.isRuntimeName then
    input.hasValidSymbol &&
      (input.symbolNameMatchesCallee
        || input.functionLinkNameMatchesCallee
        || input.internalLookupMatchesSymbol
        || !input.calleeHasRealTarget)
  else
    true

def normalizedSymbol (input : Input) : Bool :=
  input.hasValidSymbol
    && calleeNamesSymbol input
    && !input.isFunctionValueInvoke
    && !input.isSequenceBuilderRuntimeCall

def run (input : Input) : Result :=
  { calleeNamesSymbol := calleeNamesSymbol input
    normalizedSymbol := normalizedSymbol input }

theorem runtime_target_requires_matching_symbol (input : Input)
    (runtimeName : input.isRuntimeName = true)
    (validSymbol : input.hasValidSymbol = true)
    (nameMismatch : input.symbolNameMatchesCallee = false)
    (linkMismatch : input.functionLinkNameMatchesCallee = false)
    (lookupMismatch : input.internalLookupMatchesSymbol = false)
    (realTarget : input.calleeHasRealTarget = true) :
    calleeNamesSymbol input = false := by
  simp [calleeNamesSymbol, runtimeName, validSymbol, nameMismatch, linkMismatch, lookupMismatch, realTarget]

theorem synthetic_runtime_label_keeps_symbol (input : Input)
    (runtimeName : input.isRuntimeName = true)
    (validSymbol : input.hasValidSymbol = true)
    (noTarget : input.calleeHasRealTarget = false) :
    calleeNamesSymbol input = true := by
  simp [calleeNamesSymbol, runtimeName, validSymbol, noTarget]

theorem indirect_calls_do_not_normalize_symbol (input : Input)
    (invoke : input.isFunctionValueInvoke = true) :
    normalizedSymbol input = false := by
  simp [normalizedSymbol, invoke]

theorem sequence_builder_calls_do_not_normalize_symbol (input : Input)
    (bridge : input.isSequenceBuilderRuntimeCall = true) :
    normalizedSymbol input = false := by
  simp [normalizedSymbol, bridge]

end ParserProofs.NativeDirectCallSymbolSelection

end

section

/- Original module: NativeObjectPartitions. -/

namespace ParserProofs.NativeObjectPartitions

def positiveCost (value : Int) : Nat :=
  max 1 value.toNat

def partitionCount (count workers totalCost budget : Nat) : Nat :=
  if workers = 0 then 0 else min count (max workers ((totalCost + budget - 1) / budget))

private def heavierFirst (leftCost leftIndex rightCost rightIndex : Nat) : Bool :=
  leftCost > rightCost || (leftCost == rightCost && leftIndex ≤ rightIndex)

private structure Bucket where
  load : Nat := 0
  members : List Nat := []
  deriving Inhabited

private def leastLoaded (buckets : Array Bucket) : Nat := Id.run do
  let mut target := 0
  let mut load := (buckets[0]!).load
  for candidate in [1:buckets.size] do
    let candidateLoad := (buckets[candidate]!).load
    if candidateLoad < load then
      target := candidate
      load := candidateLoad
  return target

def plan (weights : List Int) (workers budget : Int) : List (List Nat) := Id.run do
  let costs := weights.map positiveCost
  let count := partitionCount costs.length workers.toNat (costs.foldl (· + ·) 0) (positiveCost budget)
  if count == 0 then return []
  let heaviestFirst := costs.zipIdx.mergeSort fun (leftCost, leftIndex) (rightCost, rightIndex) =>
    heavierFirst leftCost leftIndex rightCost rightIndex
  let mut buckets := Array.replicate count ({} : Bucket)
  for (cost, index) in heaviestFirst do
    let target := leastLoaded buckets
    buckets := buckets.modify target fun bucket => ⟨bucket.load + cost, index :: bucket.members⟩
  let claimOrder := buckets.toList.zipIdx.mergeSort fun (left, leftIndex) (right, rightIndex) =>
    heavierFirst left.load leftIndex right.load rightIndex
  return claimOrder.map fun (bucket, _) => bucket.members.mergeSort

theorem positiveCost_pos (value : Int) : 0 < positiveCost value := by
  unfold positiveCost
  omega

theorem partitionCount_le_count (count workers totalCost budget : Nat) :
    partitionCount count workers totalCost budget ≤ count := by
  unfold partitionCount
  split <;> omega

theorem partitionCount_pos {count workers totalCost budget : Nat} (hasWeights : 0 < count)
    (hasWorkers : 0 < workers) : 0 < partitionCount count workers totalCost budget := by
  unfold partitionCount
  split <;> omega

end ParserProofs.NativeObjectPartitions

end

section

/- Original module: NativeSourceLocationPlan. -/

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

end

section

/- Original module: UnnamedInternalFunctionResolution. -/
set_option warningAsError true

namespace ParserProofs.UnnamedInternalFunctionResolution

def parametersMatch (arguments : Array (Option UInt64)) (parameters : Array UInt64) : Bool :=
  arguments.size == parameters.size &&
    (Array.range arguments.size).all fun index =>
      match arguments.getD index none with
      | none => false
      | some argument => argument == parameters.getD index 0

def select (arguments : Array (Option UInt64)) (candidates : Array (Array UInt64)) : Option Nat :=
  let exactMatches := (Array.range candidates.size).filter fun index =>
    parametersMatch arguments (candidates.getD index #[])
  if exactMatches.size == 1 then
    exactMatches[0]?
  else if candidates.size == 1 then
    some 0
  else
    none

theorem uniqueExactCandidateIsSelected :
    select #[some 2] #[#[1], #[2]] = some 1 := by decide +kernel

theorem soleCandidateIsFallback :
    select #[none] #[#[2]] = some 0 := by decide +kernel

theorem soleCandidateFallsBackWhenTypeDiffers :
    select #[some 1] #[#[2]] = some 0 := by decide +kernel

theorem multipleUnknownCandidatesAreAmbiguous :
    select #[none] #[#[1], #[2]] = none := by decide +kernel

theorem multipleExactCandidatesAreAmbiguous :
    select #[some 1] #[#[1], #[1]] = none := by decide +kernel

theorem noCandidatesRemainUnresolved :
    select #[some 1] #[] = none := by decide +kernel

end ParserProofs.UnnamedInternalFunctionResolution

end
