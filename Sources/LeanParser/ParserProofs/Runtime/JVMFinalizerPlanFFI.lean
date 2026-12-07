import ParserProofs.JVMFinalizerPlan
import ParserProofs.Runtime.LeanBatch

namespace ParserProofs.Runtime.JVMFinalizerPlanFFI

open ParserProofs.JVMFinalizerPlan
open ParserProofs.Runtime.LeanBatch

private def decodeDepth (word : UInt64) : Option Nat :=
  if word == (18446744073709551615 : UInt64) then none else some word.toNat

@[export kswiftk_lean_jvm_exited_finalizer_indices]
def exitedFinalizerIndicesBatch (context inputCount : USize) : IO Unit := do
  let leavingLoop := decodeDepth (← read context 0)
  let leavingInline := decodeDepth (← read context 1)
  let mut loopDepths := #[]
  for index in [2:inputCount.toNat] do
    loopDepths := loopDepths.push (← read context (USize.ofNat index)).toNat
  for index in exitedFinalizerIndices loopDepths leavingLoop leavingInline do
    append context (UInt64.ofNat index)

@[export kswiftk_lean_jvm_live_finalizer_regions]
def liveFinalizerRegionsBatch (context inputCount : USize) : IO Unit := do
  let regionDepth := (← read context 0).toNat
  let mut activeStarts := #[]
  for index in [1:inputCount.toNat] do
    activeStarts := activeStarts.push ((← read context (USize.ofNat index)) != 0)
  for index in liveFinalizerRegions regionDepth activeStarts do
    append context (UInt64.ofNat index)

end ParserProofs.Runtime.JVMFinalizerPlanFFI
