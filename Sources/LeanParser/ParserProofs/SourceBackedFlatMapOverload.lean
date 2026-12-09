set_option warningAsError true

namespace ParserProofs

inductive FlatMapFamily where
  | sequence
  | iterable
  deriving DecidableEq, Repr

structure FlatMapCandidate where
  isFunction : Bool
  isSourceBacked : Bool
  hasSignature : Bool
  parameterCount : Nat
  hasReceiver : Bool
  receiverIsIterable : Bool
  hasTransformFunction : Bool
  transformReturnsSequence : Bool
  deriving DecidableEq, Repr

def candidateIsEligible (family : FlatMapFamily) (candidate : FlatMapCandidate) : Bool :=
  candidate.isFunction
    && candidate.isSourceBacked
    && candidate.hasSignature
    && candidate.parameterCount == 1
    && candidate.hasReceiver
    && (match family with
      | .sequence => true
      | .iterable => candidate.receiverIsIterable)

def candidateMatchesTransform (family : FlatMapFamily) (lambdaReturnsSequence : Bool)
    (candidate : FlatMapCandidate) : Bool :=
  candidateIsEligible family candidate
    && candidate.hasTransformFunction
    && candidate.transformReturnsSequence == lambdaReturnsSequence

def firstCandidateIndex (predicate : FlatMapCandidate → Bool) :
    List FlatMapCandidate → Nat → Option Nat
  | [], _ => none
  | candidate :: rest, index =>
      if predicate candidate then some index else firstCandidateIndex predicate rest (index + 1)

def selectSourceBackedFlatMapOverload (family : FlatMapFamily) (lambdaReturnsSequence : Bool)
    (candidates : List FlatMapCandidate) : Option Nat :=
  match firstCandidateIndex (candidateMatchesTransform family lambdaReturnsSequence) candidates 0 with
  | some index => some index
  | none => firstCandidateIndex (candidateIsEligible family) candidates 0


end ParserProofs
