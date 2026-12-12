import Std.Data.HashSet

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

partial def firstMatchingNominal [Monad m] [Inhabited (m (Option UInt32))]
    (queries : Queries m) (pending : List UInt32) (visited : Std.HashSet UInt32) :
    m (Option UInt32) := do
  match pending with
  | [] => return none
  | candidate :: rest =>
    let candidate ← queries.readableCapture candidate
    match ← queries.inspect candidate with
    | .terminal => firstMatchingNominal queries rest visited
    | .nominal readable symbol =>
      if ← queries.matchesNominal symbol then return some readable
      firstMatchingNominal queries rest visited
    | .intersection parts =>
      firstMatchingNominal queries (parts ++ rest) visited
    | .parameter symbol capture =>
      let bounds ← parameterBounds queries visited symbol capture
      firstMatchingNominal queries (bounds ++ rest) (visited.insert symbol)

end ParserProofs.TypeGraph
