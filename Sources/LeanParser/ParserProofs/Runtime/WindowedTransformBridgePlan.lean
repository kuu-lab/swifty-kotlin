import ParserProofs.WindowedTransformBridgePlan

namespace ParserProofs.Runtime.WindowedTransformBridgePlan

structure Input where
  callableFlags : Array UInt64

structure Result where
  valid : UInt8
  callableIndex : UInt64
  stepArgumentIndex : UInt64
  partialWindowsArgumentIndex : UInt64
  closureArgumentIndex : UInt64

private def encodeIndex : Option Nat → UInt64
  | none => UInt64.ofNat 18446744073709551615
  | some index => UInt64.ofNat index

-- @describe word
def run (input : Input) : Result :=
  let callableFlags := input.callableFlags.map fun flag => flag != 0
  match ParserProofs.planWindowedTransformBridge callableFlags with
  | none => ⟨0, 0, UInt64.ofNat 18446744073709551615, UInt64.ofNat 18446744073709551615, UInt64.ofNat 18446744073709551615⟩
  | some plan =>
      ⟨1, UInt64.ofNat plan.callableIndex,
        encodeIndex plan.stepArgumentIndex,
        encodeIndex plan.partialWindowsArgumentIndex,
        encodeIndex plan.closureArgumentIndex⟩

end ParserProofs.Runtime.WindowedTransformBridgePlan
