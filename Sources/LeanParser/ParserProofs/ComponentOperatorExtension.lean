import Std

namespace ParserProofs.ComponentOperatorExtension

structure Candidate where
  symbol : UInt32
  isFunction : Bool
  isOperator : Bool
  receiverMatches : Bool

def Candidate.isEligible (candidate : Candidate) : Bool :=
  candidate.isFunction && candidate.isOperator && candidate.receiverMatches

def scopedWinner (candidates : List Candidate) : Option UInt32 :=
  (candidates.find? Candidate.isEligible).map Candidate.symbol

def fallbackWinner (candidates : List Candidate) : Option UInt32 :=
  candidates.foldl (fun best candidate =>
    if candidate.isEligible then
      some (best.elim candidate.symbol fun previous =>
        if candidate.symbol.toInt32 < previous.toInt32 then candidate.symbol else previous)
    else best) none

def select [Monad m] (inScope fallback : m (List Candidate)) : m (Option UInt32) := do
  match scopedWinner (← inScope) with
  | some winner => pure (some winner)
  | none => return fallbackWinner (← fallback)

theorem eligibleHeadWins (candidate : Candidate) (rest : List Candidate)
    (eligible : candidate.isEligible = true) :
    scopedWinner (candidate :: rest) = some candidate.symbol := by
  simp [scopedWinner, List.find?, eligible]

theorem ineligibleHeadIsSkipped (candidate : Candidate) (rest : List Candidate)
    (ineligible : candidate.isEligible = false) :
    scopedWinner (candidate :: rest) = scopedWinner rest := by
  simp [scopedWinner, List.find?, ineligible]

end ParserProofs.ComponentOperatorExtension
