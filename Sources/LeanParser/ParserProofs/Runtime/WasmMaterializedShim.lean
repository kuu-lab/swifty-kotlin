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

-- @describe scalar
def run (input : Input) : Result :=
  let order := probes (input.hasLinkPrefix == 1) (input.isImportedLibrary == 1)
    (input.hasInnerName == 1) (input.isSyntheticInnerName == 1)
  ⟨order.foldr (fun probe rest => probe.code ||| (rest <<< 3)) 0⟩

example : (run ⟨1, 1, 1, 0⟩).probeOrder = 0o54321 := by decide

end ParserProofs.Runtime.WasmMaterializedShim
