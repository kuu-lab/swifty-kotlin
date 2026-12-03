import ParserProofs.MavenVersion

namespace ParserProofs.MavenRequests

open ParserProofs.MavenVersion

structure MRRequest where
  parts : List Part
  strict : Bool

private def mrAbsent : MRRequest := { parts := [], strict := false }

private def mrAt (requests : Array MRRequest) (position : Nat) : MRRequest :=
  (requests[position]?).getD mrAbsent

private def mrStrictAt (requests : Array MRRequest) (position : Nat) : Bool :=
  (mrAt requests position).strict

/-- Positions eligible for selection: the strict subsequence when any strict
request exists, otherwise the whole arrival-order request sequence. -/
def mrPoolPositions (requests : Array MRRequest) : List Nat :=
  let positions := List.range requests.size
  if positions.any (mrStrictAt requests) then
    positions.filter (mrStrictAt requests)
  else
    positions

private def mrCompare (requests : Array MRRequest) (left right : Nat) : Ordering :=
  compareVersion (mrAt requests left).parts (mrAt requests right).parts

/-- `position` is the first maximum in the eligible positions: no eligible
request compares greater, and no earlier eligible request is comparison-equal.
Because selection returns positions rather than versions, equal-comparing but
differently spelled coordinates remain distinct. -/
def mrFirstMax (requests : Array MRRequest) (pool : List Nat) (position : Nat) : Bool :=
  pool.contains position &&
    pool.all fun other =>
      mrCompare requests other position != .gt &&
        (if other < position then mrCompare requests other position != .eq else true)

/-- Selects the first position satisfying `mrFirstMax`. The direct specification
is intentional: request lists per module are small, and making the specification
executable keeps the production result tied to the proved predicate. -/
def mrSelect (requests : Array MRRequest) : Option Nat :=
  let pool := mrPoolPositions requests
  pool.find? fun position => mrFirstMax requests pool position

theorem mrSelect_iff (requests : Array MRRequest) (position : Nat) :
    mrSelect requests = some position ↔
      mrFirstMax requests (mrPoolPositions requests) position = true ∧
        ∃ before after, mrPoolPositions requests = before ++ position :: after ∧
          ∀ other ∈ before, mrFirstMax requests (mrPoolPositions requests) other = false := by
  simpa [mrSelect] using
    (List.find?_eq_some_iff_append (xs := mrPoolPositions requests)
      (p := fun candidate => mrFirstMax requests (mrPoolPositions requests) candidate)
      (b := position))

theorem mrSelect_mem_pool {requests : Array MRRequest} {position : Nat}
    (selected : mrSelect requests = some position) :
    position ∈ mrPoolPositions requests := by
  have specification := (mrSelect_iff requests position).mp selected
  obtain ⟨before, after, poolShape, _⟩ := specification.2
  rw [poolShape]
  exact List.mem_append.2 (Or.inr List.mem_cons_self)

end ParserProofs.MavenRequests
