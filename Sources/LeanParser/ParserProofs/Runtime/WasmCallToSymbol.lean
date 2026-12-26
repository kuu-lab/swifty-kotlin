set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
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
end

section
namespace ParserProofs.Runtime.WasmPrimitiveOps

structure Input where
  operations : Array UInt64

structure Result where
  words : Array UInt64

def plan : UInt64 → UInt64
  | 0 => 0x7c
  | 1 => 0x7d
  | 2 => 0x7e
  | 3 => 0x7f
  | 4 => 0x81
  | 5 => 0x151
  | 6 => 0x152
  | 7 => 0x153
  | 8 => 0x157
  | 9 => 0x155
  | 10 => 0x159
  | 11 => 0x83
  | 12 => 0x84
  | 13 => 0x150
  | 14 => 0x200
  | 15 => 0x37d
  | _ => 0x400

-- @describe word ParserProofs.Runtime.WasmPrimitiveOps.run
def run (input : Input) : Result := ⟨input.operations.map plan⟩

end ParserProofs.Runtime.WasmPrimitiveOps
end

section
namespace ParserProofs.Runtime.WasmExternSymbolAddress

inductive Resolution where
  | externalSymbol (index : UInt64)
  | declaration (index : UInt64)
  | helper
  | unresolved
  deriving DecidableEq, Repr

def resolve (externalIndex : Option UInt64) (declarationIndices : Array UInt64)
    (hasHelper : Bool) : Resolution :=
  match externalIndex with
  | some index => .externalSymbol index
  | none =>
    let fallback := if hasHelper then .helper else .unresolved
    match declarationIndices[0]? with
    | none => fallback
    | some index =>
      if declarationIndices.all (· == index) then .declaration index else fallback

theorem externalPrecedesDeclarationsAndHelper (index : UInt64) (indices : Array UInt64)
    (hasHelper : Bool) :
    resolve (some index) indices hasHelper = .externalSymbol index := rfl

theorem declarationPrecedesHelper (indices : Array UInt64) (index : UInt64) (hasHelper : Bool)
    (first : indices[0]? = some index) (same : indices.all (· == index) = true) :
    resolve none indices hasHelper = .declaration index := by
  simp [resolve, first, same]

theorem conflictingDeclarationsUseFallback (indices : Array UInt64) (index : UInt64)
    (hasHelper : Bool) (first : indices[0]? = some index)
    (conflict : indices.all (· == index) = false) :
    resolve none indices hasHelper = (if hasHelper then .helper else .unresolved) := by
  simp [resolve, first, conflict]

structure Input where
  declarationIndices : Array UInt64
  hasExternal : Bool
  externalIndex : UInt64
  hasHelper : Bool

structure Result where
  route : UInt8
  index : UInt64

-- @describe word ParserProofs.Runtime.WasmExternSymbolAddress.run
def run (input : Input) : Result :=
  let external := if input.hasExternal then some input.externalIndex else none
  match resolve external input.declarationIndices input.hasHelper with
  | .externalSymbol index => ⟨0, index⟩
  | .declaration index => ⟨1, index⟩
  | .helper => ⟨2, 0⟩
  | .unresolved => ⟨3, 0⟩

end ParserProofs.Runtime.WasmExternSymbolAddress

namespace ParserProofs.Runtime.WasmMaterializedShim

inductive Probe where
  | existingHelper
  | stdlibIntrinsic
  | linkNameShim
  | innerNameShim
  | memberThunk
  deriving DecidableEq

def probes (hasLinkPrefix isImportedLibrary hasInnerName isSyntheticInnerName : Bool) :
    List Probe :=
  if hasLinkPrefix && isImportedLibrary && hasInnerName && !isSyntheticInnerName then
    [.existingHelper, .stdlibIntrinsic, .linkNameShim, .innerNameShim, .memberThunk]
  else []

theorem probes_empty_iff (linkPrefix imported inner synthetic : Bool) :
    probes linkPrefix imported inner synthetic = [] ↔
      linkPrefix = false ∨ imported = false ∨ inner = false ∨ synthetic = true := by
  cases linkPrefix <;> cases imported <;> cases inner <;> cases synthetic <;> decide

def Probe.code : Probe → UInt16
  | .existingHelper => 1
  | .stdlibIntrinsic => 2
  | .linkNameShim => 3
  | .innerNameShim => 4
  | .memberThunk => 5

structure Result where
  probeOrder : UInt16

structure Input where
  hasLinkPrefix : UInt8
  isImportedLibrary : UInt8
  hasInnerName : UInt8
  isSyntheticInnerName : UInt8

-- @describe scalar ParserProofs.Runtime.WasmMaterializedShim.run
def run (input : Input) : Result :=
  let order := probes (input.hasLinkPrefix == 1) (input.isImportedLibrary == 1)
    (input.hasInnerName == 1) (input.isSyntheticInnerName == 1)
  ⟨order.foldr (fun probe rest => probe.code ||| (rest <<< 3)) 0⟩

end ParserProofs.Runtime.WasmMaterializedShim
end
