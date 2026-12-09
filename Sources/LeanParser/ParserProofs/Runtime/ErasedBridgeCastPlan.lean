import ParserProofs.ErasedBridgeChecks

namespace ParserProofs.Runtime.ErasedBridgeCastPlan

open ParserProofs.ErasedBridgeChecks

structure ScanInput where
  bytes : ByteArray
  nodeCount : UInt64
  implementationRaw : UInt64
  dispatchRaw : UInt64
  implementationStartRaw : UInt64
  dispatchStartRaw : UInt64
  nullableAnyRaw : UInt64
  allowNonTypeParameterDispatch : Bool

structure ScanResult where
  words : Array UInt64

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let nodes := parseNodes input.bytes.toList input.nodeCount.toNat
  match argumentCastPlan nodes input.implementationRaw.toNat input.dispatchRaw.toNat
      input.implementationStartRaw.toNat input.dispatchStartRaw.toNat input.nullableAnyRaw.toNat
      input.allowNonTypeParameterDispatch with
  | none => ⟨#[]⟩
  | some plan =>
    ⟨#[UInt64.ofNat plan.targetRaw, UInt64.ofNat plan.dispatchBoundRaw,
      if plan.targetNullable then 1 else 0]⟩

end ParserProofs.Runtime.ErasedBridgeCastPlan
