import ParserProofs.ZipCompressionPlan

namespace ParserProofs.Runtime.ZipCompressionPlan

structure Request where
  method : UInt16

structure Result where
  action : UInt8

-- @describe scalar
def run (request : Request) : Result :=
  match ParserProofs.ZipCompressionPlan.action request.method.toNat with
  | .stored => ⟨0⟩
  | .deflate => ⟨1⟩
  | .unsupported => ⟨2⟩

end ParserProofs.Runtime.ZipCompressionPlan
