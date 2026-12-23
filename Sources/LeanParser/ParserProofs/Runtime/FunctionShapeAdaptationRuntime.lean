import ParserProofs.FunctionShapeAdaptation

namespace ParserProofs.Runtime.ContextualFunctionConversion

structure Input where
  sourceContexts : UInt64
  sourceHasReceiver : Bool
  sourceParams : UInt64
  targetContexts : UInt64
  targetHasReceiver : Bool
  targetParams : UInt64

structure Result where
  accepted : Bool
  contextEnd : UInt64
  paramsStart : UInt64

-- @describe word ParserProofs.Runtime.ContextualFunctionConversion.run
def run (input : Input) : Result :=
  match ParserProofs.ContextualFunctionConversion.plan input.sourceContexts.toNat
    input.sourceHasReceiver input.sourceParams.toNat input.targetContexts.toNat
    input.targetHasReceiver input.targetParams.toNat with
  | none => ⟨false, 0, 0⟩
  | some layout => ⟨true, layout.contextEnd.toUInt64, layout.paramsStart.toUInt64⟩

end ParserProofs.Runtime.ContextualFunctionConversion

namespace ParserProofs.Runtime.FunctionValueSAMWrapper

open ParserProofs.FunctionValueSAMWrapper

structure Input where
  sourceCanBeNull : UInt8
  targetCanBeNull : UInt8
  hasInvoke : UInt8

structure Result where
  planCode : UInt8

-- @describe scalar ParserProofs.Runtime.FunctionValueSAMWrapper.run
def run (input : Input) : Result :=
  ⟨match plan (input.sourceCanBeNull != 0) (input.targetCanBeNull != 0) (input.hasInvoke != 0) with
  | .noWrapper => 0
  | .direct => 1
  | .nullPreserving => 2⟩

end ParserProofs.Runtime.FunctionValueSAMWrapper

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.SamFactoryLambdaArity

open ParserProofs.SamFactoryRefinement

structure ArityInput where
  lambdaParams : UInt64
  functionParams : UInt64

structure ArityResult where
  accepts : Bool

-- @describe word ParserProofs.Runtime.SamFactoryLambdaArity.run
def run (input : ArityInput) : ArityResult :=
  ⟨acceptsLambdaArity input.lambdaParams.toNat input.functionParams.toNat⟩

end ParserProofs.Runtime.SamFactoryLambdaArity
end

section
namespace ParserProofs.Runtime.SamFactoryRefinement

open ParserProofs.SamFactoryRefinement

structure ScanInput where
  candidateWords : Array UInt64

structure ScanResult where
  allowsRefinement : Bool

-- Each candidate is [width, annotated, suspend, receiver, parameter count,
-- parameter types..., context receiver types...]. Width excludes itself and
-- is zero for a missing shape. Receiver zero denotes absence.
private def decodeCandidates : Nat → List UInt64 → List Candidate → Option (List Candidate)
  | _, [], candidates => some candidates.reverse
  | 0, _, _ => none
  | fuel + 1, width :: words, candidates =>
    let (fields, remaining) := words.splitAt width.toNat
    if fields.length != width.toNat then none else
      match fields with
      | annotated :: suspend :: receiver :: paramCount :: types =>
        let (params, contextReceivers) := types.splitAt paramCount.toNat
        if params.length != paramCount.toNat then none else
          let candidate : Candidate :=
            ⟨⟨params, receiver, contextReceivers, suspend == 1⟩, annotated == 1⟩
          decodeCandidates fuel remaining (candidate :: candidates)
      | _ => none

-- @describe word ParserProofs.Runtime.SamFactoryRefinement.run
def run (input : ScanInput) : ScanResult :=
  let candidates := decodeCandidates input.candidateWords.size input.candidateWords.toList []
  ⟨candidates.any allowsReturnTypeRefinement⟩

end ParserProofs.Runtime.SamFactoryRefinement
end
