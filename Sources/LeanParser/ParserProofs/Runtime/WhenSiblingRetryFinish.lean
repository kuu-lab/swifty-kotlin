import ParserProofs.WhenSiblingRetry

open ParserProofs.WhenSiblingRetry

namespace ParserProofs.Runtime.WhenSiblingRetryFinish

structure Input where
  adopted : Bool
  hasErrors : Bool
  isNothing : Bool

structure Result where
  restoreErrors : Bool
  addSibling : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨restore input.adopted input.hasErrors,
   isSibling (!input.adopted) input.isNothing⟩

end ParserProofs.Runtime.WhenSiblingRetryFinish
