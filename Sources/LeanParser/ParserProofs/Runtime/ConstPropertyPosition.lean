import ParserProofs.ConstPropertyValidation

namespace ParserProofs.Runtime.ConstPropertyPosition

open ParserProofs.ConstPropertyValidation

structure Input where
  site : OwnerSite
  isVar : Bool

structure Result where
  invalidPosition : Bool
  mutableProperty : Bool

-- @describe scalar
def run (input : Input) : Result :=
  ⟨invalidPosition input.site, input.isVar⟩

end ParserProofs.Runtime.ConstPropertyPosition
