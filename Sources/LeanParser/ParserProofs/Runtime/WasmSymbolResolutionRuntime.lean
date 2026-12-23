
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
