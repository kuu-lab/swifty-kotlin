import ParserProofs.SemaOverrideDispatch

namespace ParserProofs.Runtime.CallArityEligibility

structure ScanInput where
  bytes : ByteArray
  defaultCount : UInt64
  parameterCount : UInt64
  argumentCount : UInt64

structure ScanResult where
  accepted : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  let flags := input.bytes.data.toList.map (· != 0)
  let defaults := flags.take input.defaultCount.toNat
  let varargs := flags.drop input.defaultCount.toNat
  let params : AMParams := ⟨varargs.toArray, defaults.toArray, #[]⟩
  ⟨params.acceptsArity input.parameterCount.toNat input.argumentCount.toNat⟩

end ParserProofs.Runtime.CallArityEligibility
