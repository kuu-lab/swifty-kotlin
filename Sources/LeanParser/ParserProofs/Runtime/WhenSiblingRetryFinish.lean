import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryFinish

structure Input where
  adopted : UInt8
  hasErrors : UInt8
  isNothing : UInt8

structure Result where
  restoreErrors : UInt8
  addSibling : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  let adopted := input.adopted != 0
  ⟨if restore adopted (input.hasErrors != 0) then 1 else 0,
   if isSibling (!adopted) (input.isNothing != 0) then 1 else 0⟩

end ParserProofs.Runtime.WhenSiblingRetryFinish
