namespace ParserProofs.LocalOperatorExtension

inductive CandidateFact where
  | hasLocalBinding
  | hasSymbol
  | isFunction
  | isLocalFunction
  | isOperatorFunction
  | hasSignature
  | hasDeclaredReceiver
  | declaresExtensionReceiver
  | isHidden
  | isAccessible
  | isReplacedExpect
  | receiverMatches
  | isViable
  deriving DecidableEq

def eligible (hasCall : Bool) (query : CandidateFact → Bool) : Bool :=
  if !(query .hasLocalBinding) then false
  else if !(query .hasSymbol) then false
  else if !(query .isFunction) then false
  else if !(query .isLocalFunction) then false
  else if !(query .isOperatorFunction) then false
  else if !(query .hasSignature) then false
  else if !(query .hasDeclaredReceiver) then false
  else if !(query .declaresExtensionReceiver) then false
  else if query .isHidden then false
  else if !(query .isAccessible) then false
  else if query .isReplacedExpect then false
  else if !(query .receiverMatches) then false
  else if hasCall then query .isViable
  else true

def passingCheapQuery (viable : Bool) : CandidateFact → Bool
  | .isHidden => false
  | .isReplacedExpect => false
  | .isViable => viable
  | _ => true

def scanFrom (hasCall : Bool) (query : Nat → CandidateFact → Bool) (index : Nat) : Nat → List Nat
  | 0 => []
  | remaining + 1 =>
    if eligible hasCall (query index) then
      index :: scanFrom hasCall query (index + 1) remaining
    else
      scanFrom hasCall query (index + 1) remaining

def select (receiverIsError : Bool) (candidateCount : Nat) (hasCall : Bool)
    (query : Nat → CandidateFact → Bool) : List Nat :=
  if receiverIsError then [] else scanFrom hasCall query 0 candidateCount

theorem error_receiver_selects_no_candidates (candidateCount : Nat) (hasCall : Bool)
    (query : Nat → CandidateFact → Bool) :
    select true candidateCount hasCall query = [] := by
  rfl

theorem no_call_viability_irrelevant (query : CandidateFact → Bool) (viable : Bool) :
    eligible false (fun fact => if fact = .isViable then viable else query fact) =
      eligible false query := by
  simp [eligible]

theorem nonviable_candidate_is_rejected_with_call :
    eligible true (passingCheapQuery false) = false := by
  native_decide

theorem viable_candidate_is_accepted_with_call :
    eligible true (passingCheapQuery true) = true := by
  native_decide

theorem cheap_candidate_is_accepted_without_call :
    eligible false (passingCheapQuery false) = true := by
  native_decide

theorem scan_skips_ineligible_candidate (hasCall : Bool) (query : Nat → CandidateFact → Bool)
    (index remaining : Nat) (rejected : eligible hasCall (query index) = false) :
    scanFrom hasCall query index (remaining + 1) =
      scanFrom hasCall query (index + 1) remaining := by
  simp [scanFrom, rejected]

theorem scan_keeps_eligible_candidate_first (hasCall : Bool) (query : Nat → CandidateFact → Bool)
    (index remaining : Nat) (accepted : eligible hasCall (query index) = true) :
    scanFrom hasCall query index (remaining + 1) =
      index :: scanFrom hasCall query (index + 1) remaining := by
  simp [scanFrom, accepted]

end ParserProofs.LocalOperatorExtension
