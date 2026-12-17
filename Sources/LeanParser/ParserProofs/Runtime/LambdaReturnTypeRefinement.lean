import ParserProofs.LambdaReturnTypeOverload

namespace ParserProofs.Runtime.LambdaReturnTypeRefinement

structure Input where
  mappedReturns : ByteArray
  hasFunctionArgument : Bool

structure Result where
  words : Array UInt64

-- @describe word
def run (input : Input) : Result :=
  let mappedReturns := input.mappedReturns.toList.map fun value =>
    if value == 0 then none else some (value == 2)
  match LambdaReturnTypeOverload.refine input.hasFunctionArgument mappedReturns with
  | .resolveOriginal => ⟨#[0]⟩
  | .resolveCandidate index => ⟨#[1, UInt64.ofNat index]⟩
  | .ambiguous indices => ⟨#[2] ++ (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.LambdaReturnTypeRefinement
