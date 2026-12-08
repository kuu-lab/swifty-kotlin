/- Typed word-ABI bridge for primitive `floorDiv` user-extension override. -/
import ParserProofs.PrimitiveFloorDivOverride

namespace ParserProofs.Runtime.PrimitiveFloorDivOverride

structure ScanInput where
  candidates : Array UInt64
  receiverIsPrimitive : Bool

structure ScanResult where
  hasUserExtension : Bool

-- @describe word
def run (input : ScanInput) : ScanResult :=
  ⟨ParserProofs.PrimitiveFloorDivOverride.hasUserExtension
    input.receiverIsPrimitive input.candidates⟩

end ParserProofs.Runtime.PrimitiveFloorDivOverride
