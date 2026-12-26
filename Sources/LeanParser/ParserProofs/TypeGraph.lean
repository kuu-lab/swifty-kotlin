import Std.Data.HashSet.Lemmas
import ParserProofs.DistinctPath

namespace ParserProofs.TypeGraph

inductive Node where
  | terminal
  | nominal (readable symbol : UInt32)
  | intersection (parts : List UInt32)
  | parameter (symbol : UInt32) (capture : Option UInt32)

structure Queries (m : Type → Type) where
  readableCapture : UInt32 → m UInt32
  inspect : UInt32 → m Node
  declaredBounds : UInt32 → m (List UInt32)
  matchesNominal : UInt32 → m Bool

def parameterBounds [Monad m] (queries : Queries m) (visited : Std.HashSet UInt32)
    (symbol : UInt32) (capture : Option UInt32) : m (List UInt32) :=
  if visited.contains symbol then pure []
  else match capture with
    | some upper => pure [upper]
    | none => queries.declaredBounds symbol

theorem visitedParameterSkipsBounds [Monad m] (queries : Queries m)
    (visited : Std.HashSet UInt32) (symbol : UInt32) (capture : Option UInt32)
    (seen : visited.contains symbol = true) :
    parameterBounds queries visited symbol capture = pure [] := by
  simp [parameterBounds, seen]

theorem captureTakesPrecedence [Monad m] (queries : Queries m)
    (visited : Std.HashSet UInt32) (symbol upper : UInt32)
    (unseen : visited.contains symbol = false) :
    parameterBounds queries visited symbol (some upper) = pure [upper] := by
  simp [parameterBounds, unseen]

-- The callback may intern new types; an initial arena count is not a sound
-- bound. Distinct IDs on a path belong to the actual finite UInt32 domain.
open ParserProofs.DistinctPath (DistinctPath emptyPath extendPath extendPathDecreases)

private abbrev SearchM (m : Type → Type) :=
  ExceptT Unit (StateT (Std.HashSet UInt32) m)

private def firstChild [Monad m] (children : List UInt32)
    (visit : UInt32 → SearchM m (Option UInt32)) : SearchM m (Option UInt32) := do
  for child in children do
    if let some found ← visit child then return some found
  return none

-- A newly visited parameter starts a fresh structural segment; the global
-- visited-symbol set still survives all siblings. The two checked distinct
-- paths give a lexicographically decreasing measure, not a depth cap.
-- Structural cycles are malformed; reject the entire traversal rather than
-- selecting a sibling. Repeated nodes on separate paths remain observable.
private def visit [Monad m] (queries : Queries m)
    (parameters active : DistinctPath) (candidate : UInt32) : SearchM m (Option UInt32) := do
  let candidate ← liftM (queries.readableCapture candidate)
  if cycle : candidate ∈ active.val then throw ()
  else
    match ← liftM (queries.inspect candidate) with
    | .terminal => return none
    | .nominal readable symbol =>
      return if ← liftM (queries.matchesNominal symbol) then some readable else none
    | .intersection parts =>
      firstChild parts (fun child =>
        visit queries parameters (extendPath active candidate cycle) child)
    | .parameter symbol capture =>
      let visited ← get
      if visited.contains symbol then return none
      if repeated : symbol ∈ parameters.val then throw ()
      else
        let bounds ← liftM (parameterBounds queries visited symbol capture)
        modify (·.insert symbol)
        firstChild bounds (fun child =>
          visit queries (extendPath parameters symbol repeated) emptyPath child)
termination_by (UInt32.size - parameters.val.length, UInt32.size - active.val.length)
decreasing_by
  · exact Prod.Lex.right _ (extendPathDecreases active candidate cycle)
  · exact Prod.Lex.left _ _ (extendPathDecreases parameters symbol repeated)

def firstMatchingNominal [Monad m]
    (queries : Queries m) (pending : List UInt32) (visited : Std.HashSet UInt32) :
    m (Option UInt32) := do
  let (result, _) ← ((firstChild pending (visit queries emptyPath emptyPath)).run).run visited
  match result with
  | .ok found => return found
  | .error () => return none

end ParserProofs.TypeGraph
