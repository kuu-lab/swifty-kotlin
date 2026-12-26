import ParserProofs.LambdaConversionPlans

section

/-
Word-ABI scan wrapper for ordinary lambda closure-capture eligibility.
-/

namespace ParserProofs.Runtime.ClosureLambdaCapturePrefix

structure Input where
  words : Array UInt64

structure Result where
  captureCounts : Array UInt64

-- @describe word ParserProofs.Runtime.ClosureLambdaCapturePrefix.run
def run (input : Input) : Result :=
  ⟨(ParserProofs.ClosureLambdaCapturePrefix.plan input.words).getD #[]⟩

end ParserProofs.Runtime.ClosureLambdaCapturePrefix

end

section


namespace ParserProofs.Runtime.ErasedGenericReturnLambdaClaims

structure Input where
  words : Array UInt64

structure Output where
  words : Array UInt64

-- @describe word ParserProofs.Runtime.ErasedGenericReturnLambdaClaims.run
def run (input : Input) : Output :=
  { words := ParserProofs.ErasedGenericReturnLambdaClaims.collectEncoded input.words }

end ParserProofs.Runtime.ErasedGenericReturnLambdaClaims

end

section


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

-- @describe scalar ParserProofs.Runtime.SamFactoryLambdaArity.run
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

end

section


namespace ParserProofs.Runtime.InlineLambdaCapturePlan

open ParserProofs

-- @describe word ParserProofs.Runtime.InlineLambdaCapturePlan.run
def run (input : InlineLambdaCapturePlanInput) : InlineLambdaCapturePlanResult :=
  inlineLambdaCapturePlan input

end ParserProofs.Runtime.InlineLambdaCapturePlan

namespace ParserProofs.Runtime.InlineLambdaResolution

structure Input where
  words : Array UInt64
  producerCount : UInt64
  hasDirectSymbol : Bool
  directSymbol : UInt64

structure Result where
  valid : Bool
  hasSymbol : Bool
  symbol : UInt64
  hasCapture : Bool
  capture : UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def decodeProducers (words : Array UInt64) : Option (List ParserProofs.InlineLambdaResolution.Producer) := Id.run do
  if words.isEmpty then return none
  let count := (wordAt words 0).toNat
  if count > words.size then return none
  let mut producers : Array ParserProofs.InlineLambdaResolution.Producer := #[]
  let mut cursor := 1
  for _ in [0:count] do
    if cursor >= words.size then return none
    let nameCount := (wordAt words cursor).toNat
    let flagsStart := cursor + 1 + nameCount
    if flagsStart + 4 > words.size then return none
    let bytesValid := (List.range nameCount).all fun offset =>
      (wordAt words (cursor + 1 + offset)).toNat < 256
    if !bytesValid then return none
    let name := (List.range nameCount).map fun offset =>
      (wordAt words (cursor + 1 + offset)).toUInt8
    let hasArgument := wordAt words flagsStart != 0
    let argumentSymbol := wordAt words (flagsStart + 1)
    let hasCapture := wordAt words (flagsStart + 2) != 0
    let captureArgument := wordAt words (flagsStart + 3)
    producers := producers.push {
      calleeNameBytes := name
      argumentSymbol := if hasArgument then some argumentSymbol.toNat else none
      captureArgument := if hasCapture then some captureArgument.toNat else none
    }
    cursor := flagsStart + 4
  if cursor != words.size then return none
  return some producers.toList

-- @describe word ParserProofs.Runtime.InlineLambdaResolution.run
def run (input : Input) : Result := Id.run do
  if input.words.isEmpty then return ⟨false, false, 0, false, 0⟩
  let functionCount := (wordAt input.words 0).toNat
  if functionCount + 1 > input.words.size then return ⟨false, false, 0, false, 0⟩
  let functionSymbols := (List.range functionCount).map fun index =>
    (wordAt input.words (index + 1)).toNat
  let producerRecords := input.words.extract (functionCount + 1) input.words.size
  let some producers := decodeProducers producerRecords | return ⟨false, false, 0, false, 0⟩
  let directSymbol := if input.hasDirectSymbol then some input.directSymbol.toNat else none
  match ParserProofs.InlineLambdaResolution.resolve input.producerCount.toNat directSymbol functionSymbols producers with
  | none => return ⟨true, false, 0, false, 0⟩
  | some resolution =>
    match resolution.captureArgument with
    | none => return ⟨true, true, UInt64.ofNat resolution.symbol, false, 0⟩
    | some capture => return ⟨true, true, UInt64.ofNat resolution.symbol, true, UInt64.ofNat capture⟩

end ParserProofs.Runtime.InlineLambdaResolution

end

section


namespace ParserProofs.Runtime.LambdaCaptureEligibility

open ParserProofs.LambdaCaptureEligibility

structure DecisionInput where
  phase : UInt8
  lookupResult : UInt8
  candidate : UInt32
  ownReceiver : UInt32
  firstParameter : UInt32
  lastParameter : UInt32
  hasLocalValue : UInt8
  hasDelegateStorage : UInt8
  hasOuterReceiver : UInt8
  hasActiveReceiver : UInt8

structure DecisionResult where
  tag : UInt8

private def encode : Decision → UInt8
  | .reject => 0
  | .capture => 1
  | .sameOwnerReceiver => 2
  | .enclosingInnerInstance => 3
  | .semanticSymbol => 4
  | .reifiedToken => 5
  | .contractInitialization => 6

private def decodeSymbolKind : UInt8 → SymbolKind
  | 1 => .ordinary
  | 2 => .reifiedTypeParameter
  | _ => .missing

-- @describe scalar ParserProofs.Runtime.LambdaCaptureEligibility.run
def run (input : DecisionInput) : DecisionResult :=
  match input.phase with
  | 0 => ⟨encode (fromScope {
    candidate := input.candidate
    ownReceiver := input.ownReceiver
    firstParameter := input.firstParameter
    lastParameter := input.lastParameter
    hasLocalValue := input.hasLocalValue != 0
    hasDelegateStorage := input.hasDelegateStorage != 0
    hasOuterReceiver := input.hasOuterReceiver != 0
    hasActiveReceiver := input.hasActiveReceiver != 0
  })⟩
  | 2 => ⟨encode (fromSameOwnerReceiver (input.lookupResult != 0))⟩
  | 3 => ⟨encode (fromEnclosingInnerInstance (input.lookupResult != 0))⟩
  | 4 => ⟨encode (fromSemanticSymbol (decodeSymbolKind input.lookupResult))⟩
  | _ => ⟨255⟩

end ParserProofs.Runtime.LambdaCaptureEligibility

end
