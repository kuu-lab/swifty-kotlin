import Init.Data.List.Find

namespace ParserProofs.CustomIteratorSelection

structure Candidate where
  hasSymbol : Bool
  hasNoParameters : Bool
  isOperator : Bool
  isSynthetic : Bool
  isSourceBacked : Bool
  isFunction : Bool
  hasExtensionReceiver : Bool

inductive Search where
  | iteratorMember
  | hasNextMember
  | nextMember
  | bundledExtension
  deriving DecidableEq

inductive Decision where
  | candidate (index : Nat)
  | searchBundled
  | exhausted
  deriving DecidableEq

def eligible (search : Search) (candidate : Candidate) : Bool :=
  candidate.hasSymbol && candidate.hasNoParameters &&
    match search with
    | .iteratorMember =>
      candidate.isOperator && (!candidate.isSynthetic || candidate.isSourceBacked)
    | .hasNextMember | .nextMember => true
    | .bundledExtension =>
      candidate.isOperator && (!candidate.isSynthetic || candidate.isSourceBacked) &&
        candidate.isFunction && candidate.hasExtensionReceiver

def select (search : Search) (candidates : List Candidate) : Decision :=
  match candidates.findIdx? (eligible search) with
  | some index => .candidate index
  | none =>
    match search with
    | .bundledExtension => .exhausted
    | _ => .searchBundled

theorem select_candidate_iff (search : Search) (candidates : List Candidate) (index : Nat) :
    select search candidates = .candidate index ↔
      ∃ h : index < candidates.length,
        eligible search candidates[index] = true ∧
        ∀ j (hj : j < index), eligible search (candidates[j]'(Nat.lt_trans hj h)) = false := by
  have decision : select search candidates = .candidate index ↔
      candidates.findIdx? (eligible search) = some index := by
    cases found : candidates.findIdx? (eligible search) with
    | none => cases search <;> simp [select, found]
    | some selected => simp [select, found]
  simpa only [Bool.not_eq_true] using decision.trans List.findIdx?_eq_some_iff_getElem

theorem select_bundled_iff (search : Search) (candidates : List Candidate) :
    select search candidates = .searchBundled ↔
      search ≠ .bundledExtension ∧
        ∀ candidate ∈ candidates, eligible search candidate = false := by
  rw [← List.findIdx?_eq_none_iff]
  unfold select
  split
  · simp_all
  · cases search <;> simp_all

end ParserProofs.CustomIteratorSelection
