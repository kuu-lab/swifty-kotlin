import ParserProofs.JVMMetadataFunctionPlans

namespace ParserProofs.Runtime.JVMMetadataContract

structure Input where
  calls : Array UInt64
  parameterCount : UInt64
  condition : UInt64

structure Output where
  effects : Array UInt64

private def decodeCalls : List UInt64 → List (Nat × Nat)
  | parameter :: kind :: rest => (parameter.toNat, kind.toNat) :: decodeCalls rest
  | _ => []

private def encodeEffect : ParserProofs.JVMMetadataContract.Effect → List UInt64
  | .normalReturn parameter => [parameter.toUInt64, 3]
  | .callsInPlace parameter kind => [parameter.toUInt64, kind.toUInt64]

-- @describe word
def run (input : Input) : Output :=
  let effects := ParserProofs.JVMMetadataContract.plan input.parameterCount.toNat input.condition.toNat
    (decodeCalls input.calls.toList)
  ⟨(effects.flatMap encodeEffect).toArray⟩

end ParserProofs.Runtime.JVMMetadataContract
