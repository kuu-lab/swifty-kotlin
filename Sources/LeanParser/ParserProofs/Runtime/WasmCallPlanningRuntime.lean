
namespace ParserProofs.Runtime.WasmCallResultPlan

inductive ResultAction where
  | drop
  | store
  deriving DecidableEq

inductive ThrownAction where
  | none
  | clearLocal
  | captureAndClearGlobal
  | returnZeroIfThrown
  deriving DecidableEq

def resultAction (hasResultLocal : Bool) : ResultAction :=
  if hasResultLocal then .store else .drop

def thrownAction (canThrow hasThrownLocal : Bool) : ThrownAction :=
  match canThrow, hasThrownLocal with
  | false, false => .none
  | false, true => .clearLocal
  | true, true => .captureAndClearGlobal
  | true, false => .returnZeroIfThrown

theorem store_iff (hasResultLocal : Bool) :
    resultAction hasResultLocal = .store ↔ hasResultLocal = true := by
  cases hasResultLocal <;> decide

theorem clear_local_iff (canThrow hasThrownLocal : Bool) :
    thrownAction canThrow hasThrownLocal = .clearLocal ↔
      canThrow = false ∧ hasThrownLocal = true := by
  cases canThrow <;> cases hasThrownLocal <;> decide

theorem capture_and_clear_global_iff (canThrow hasThrownLocal : Bool) :
    thrownAction canThrow hasThrownLocal = .captureAndClearGlobal ↔
      canThrow = true ∧ hasThrownLocal = true := by
  cases canThrow <;> cases hasThrownLocal <;> decide

theorem return_zero_if_thrown_iff (canThrow hasThrownLocal : Bool) :
    thrownAction canThrow hasThrownLocal = .returnZeroIfThrown ↔
      canThrow = true ∧ hasThrownLocal = false := by
  cases canThrow <;> cases hasThrownLocal <;> decide

structure Input where
  hasResultLocal : UInt8
  canThrow : UInt8
  hasThrownLocal : UInt8

structure Result where
  resultCode : UInt8
  thrownCode : UInt8

-- @describe scalar ParserProofs.Runtime.WasmCallResultPlan.run
def run (input : Input) : Result :=
  let resultCode := match resultAction (input.hasResultLocal != 0) with
    | .drop => 0
    | .store => 1
  let thrownCode := match thrownAction (input.canThrow != 0) (input.hasThrownLocal != 0) with
    | .none => 0
    | .clearLocal => 1
    | .captureAndClearGlobal => 2
    | .returnZeroIfThrown => 3
  ⟨resultCode, thrownCode⟩

end ParserProofs.Runtime.WasmCallResultPlan

set_option warningAsError true

namespace ParserProofs.Runtime.WasmVirtualCallPlan

structure Input where
  dispatchKind : UInt8
  interfaceTypeID : UInt64
  lazyTypeID : UInt64
  methodSlot : UInt64
  argumentCount : UInt64

inductive Route where
  | vtable
  | fixedItable
  | dynamicItable
  | lazyIsInitialized
  | lazyGetValue
  | invalid

structure Result where
  route : Route

def select (input : Input) : Route :=
  match input.dispatchKind with
  | 0 => .vtable
  | 1 => .fixedItable
  | 2 =>
    if input.interfaceTypeID = input.lazyTypeID ∧
       input.argumentCount = 0 ∧ input.methodSlot.toInt64 ≤ 1 then
      if input.methodSlot = 0 then .lazyIsInitialized else .lazyGetValue
    else .dynamicItable
  | _ => .invalid

theorem lazyIsInitialized (lazyTypeID : UInt64) :
    select ⟨2, lazyTypeID, lazyTypeID, 0, 0⟩ = .lazyIsInitialized := by
  simp [select]

theorem lazyGetValue (lazyTypeID methodSlot : UInt64)
    (inRange : methodSlot.toInt64 ≤ 1) (nonzero : methodSlot ≠ 0) :
    select ⟨2, lazyTypeID, lazyTypeID, methodSlot, 0⟩ = .lazyGetValue := by
  simp [select, inRange, nonzero]

theorem usesDynamicLookup (actualID lazyID methodSlot argumentCount : UInt64)
    (ordinary : actualID ≠ lazyID ∨ argumentCount ≠ 0 ∨ ¬ methodSlot.toInt64 ≤ 1) :
    select ⟨2, actualID, lazyID, methodSlot, argumentCount⟩ = .dynamicItable := by
  rcases ordinary with differentType | hasArguments | outOfRange
  all_goals simp [select, *]

-- @describe scalar ParserProofs.Runtime.WasmVirtualCallPlan.run
def run (input : Input) : Result := ⟨select input⟩

end ParserProofs.Runtime.WasmVirtualCallPlan
