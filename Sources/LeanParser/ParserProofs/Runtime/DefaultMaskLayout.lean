/-
Record-shaped default mask layout scan for the generated word binding.
-/
import ParserProofs.DefaultMaskLayout

namespace ParserProofs.Runtime.DefaultMaskLayout

structure Input where
  paramCount : UInt64
  layoutCount : UInt64

structure Result where
  output : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let maskWords := ParserProofs.maskWordCount input.paramCount.toNat
  let pairs := (List.range input.layoutCount.toNat).flatMap fun index =>
    let bit := ParserProofs.maskBitOf index
    [UInt64.ofNat bit.1, UInt64.ofNat bit.2]
  ⟨([UInt64.ofNat maskWords] ++ pairs).toArray⟩

end ParserProofs.Runtime.DefaultMaskLayout
