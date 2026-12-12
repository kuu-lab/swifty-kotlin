import Init.Data.List.Lemmas

namespace ParserProofs.SamFactoryRefinement

structure InputShape where
  params : List UInt64
  receiver : UInt64
  contextReceivers : List UInt64
  isSuspend : Bool
  deriving DecidableEq

structure Candidate where
  shape : InputShape
  annotated : Bool

def acceptsLambdaArity (lambdaParams functionParams : Nat) : Bool :=
  if lambdaParams == 0 then functionParams <= 1 else lambdaParams == functionParams

def allowsReturnTypeRefinement : List Candidate → Bool
  | [] => false
  | first :: rest =>
    (rest.all fun candidate => decide (candidate.shape = first.shape)) &&
      (first.annotated || rest.any Candidate.annotated)

theorem allowsReturnTypeRefinement_iff (first : Candidate) (rest : List Candidate) :
    allowsReturnTypeRefinement (first :: rest) = true ↔
      (∀ candidate ∈ rest, candidate.shape = first.shape) ∧
      (first.annotated = true ∨ ∃ candidate ∈ rest, candidate.annotated = true) := by
  simp [allowsReturnTypeRefinement, List.all_eq_true, List.any_eq_true]

end ParserProofs.SamFactoryRefinement
