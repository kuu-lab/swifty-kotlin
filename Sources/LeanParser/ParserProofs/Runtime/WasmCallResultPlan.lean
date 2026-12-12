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

-- @describe scalar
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
