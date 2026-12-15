import ParserProofs.OverrideVisibility

namespace ParserProofs.Runtime.OverrideVisibility

open ParserProofs.OverrideVisibility

structure Input where
  child : Visibility
  base : Visibility

structure Result where
  comparison : Comparison

-- @describe scalar
def run (input : Input) : Result :=
  ⟨compare input.child input.base⟩

end ParserProofs.Runtime.OverrideVisibility
