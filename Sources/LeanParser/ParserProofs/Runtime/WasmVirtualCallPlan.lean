set_option warningAsError true

namespace ParserProofs.Runtime.WasmVirtualCallPlan

structure Input where
  dispatchKind : UInt8
  interfaceTypeID : UInt64
  lazyTypeID : UInt64
  methodSlot : UInt64
  argumentCount : UInt64

structure Result where
  route : UInt8

inductive Route where
  | vtable
  | fixedItable
  | dynamicItable
  | lazyIsInitialized
  | lazyGetValue
  | invalid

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

-- @describe scalar
def run (input : Input) : Result := ⟨(select input).toCtorIdx.toUInt8⟩

end ParserProofs.Runtime.WasmVirtualCallPlan
