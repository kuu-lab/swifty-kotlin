import SemaProofs.OverloadResolutionPlans

set_option warningAsError true

section

/- Original module: LambdaReturnTypeProbe. -/

namespace ParserProofs.Runtime.LambdaReturnTypeProbe

structure Input where
  viableCount : UInt64
  literalCount : UInt64
  literalIsInputOnly : UInt8
  allExternal : UInt8
  annotated : UInt8

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.LambdaReturnTypeProbe.run
def run (input : Input) : Result :=
  match LambdaReturnTypeOverload.afterProbe input.viableCount.toNat input.literalCount.toNat
    (input.literalIsInputOnly != 0) (input.allExternal != 0) (input.annotated != 0) with
  | .resolveOriginal => ⟨0⟩
  | .resolveViableContextually => ⟨1⟩
  | .ambiguous => ⟨2⟩
  | .refine => ⟨3⟩

end ParserProofs.Runtime.LambdaReturnTypeProbe

end

section

/- Original module: LambdaReturnTypeRefinement. -/

namespace ParserProofs.Runtime.LambdaReturnTypeRefinement

structure Input where
  mappedReturns : ByteArray
  hasFunctionArgument : Bool

structure Result where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.LambdaReturnTypeRefinement.run
def run (input : Input) : Result :=
  let mappedReturns := input.mappedReturns.toList.map fun value =>
    if value == 0 then none else some (value == 2)
  match LambdaReturnTypeOverload.refine input.hasFunctionArgument mappedReturns with
  | .resolveOriginal => ⟨#[0]⟩
  | .resolveCandidate index => ⟨#[1, UInt64.ofNat index]⟩
  | .ambiguous indices => ⟨#[2] ++ (indices.map UInt64.ofNat).toArray⟩

end ParserProofs.Runtime.LambdaReturnTypeRefinement

end

section

/- Original module: LambdaReturnTypeStart. -/

namespace ParserProofs.Runtime.LambdaReturnTypeStart

structure Input where
  blocked : UInt8
  annotated : UInt8
  unresolvedImplicitParameter : UInt8
  inputOnly : UInt8
  functionParameterCount : UInt64
  functionArgumentCount : UInt64

structure Result where
  action : UInt8

-- @describe scalar ParserProofs.Runtime.LambdaReturnTypeStart.run
def run (input : Input) : Result :=
  match LambdaReturnTypeOverload.start (input.blocked != 0) (input.annotated != 0)
    (input.unresolvedImplicitParameter != 0) (input.inputOnly != 0)
    input.functionParameterCount.toNat input.functionArgumentCount.toNat with
  | .resolveContextually => ⟨0⟩
  | .ambiguous => ⟨1⟩
  | .probe => ⟨2⟩

end ParserProofs.Runtime.LambdaReturnTypeStart

end
