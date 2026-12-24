import Std.Data.HashSet
import Std.Data.HashSet.Lemmas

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
private theorem mappedDistinct (ids : List UInt32) (distinct : ids.Nodup) :
    (ids.map UInt32.toNat).Nodup := by
  induction ids with
  | nil => simp
  | cons id rest ih =>
    simp only [List.map_cons, List.nodup_cons] at distinct ⊢
    refine ⟨?_, ih distinct.2⟩
    intro present
    obtain ⟨other, member, equal⟩ := List.mem_map.mp present
    have same : other = id := UInt32.toNat_inj.mp equal
    exact distinct.1 (same ▸ member)

private theorem distinctIDsBound (ids : List UInt32) (distinct : ids.Nodup) :
    ids.length ≤ UInt32.size := by
  have subset : ids.map UInt32.toNat ⊆ List.range UInt32.size := by
    intro n present
    obtain ⟨id, _, equal⟩ := List.mem_map.mp present
    subst n
    exact List.mem_range.mpr (UInt32.toNat_lt_size id)
  simpa using (mappedDistinct ids distinct).length_le_of_subset subset

private abbrev DistinctPath := { ids : List UInt32 // ids.Nodup }

private def emptyPath : DistinctPath := ⟨[], by simp⟩

private def extendPath (path : DistinctPath) (id : UInt32) (fresh : id ∉ path.val) :
    DistinctPath := ⟨id :: path.val, List.nodup_cons.mpr ⟨fresh, path.property⟩⟩

private theorem extendPathDecreases (path : DistinctPath) (id : UInt32)
    (fresh : id ∉ path.val) :
    UInt32.size - (extendPath path id fresh).val.length < UInt32.size - path.val.length := by
  have bound := distinctIDsBound (id :: path.val) (List.nodup_cons.mpr ⟨fresh, path.property⟩)
  simp only [List.length_cons] at bound
  simp only [extendPath, List.length_cons]
  omega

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
