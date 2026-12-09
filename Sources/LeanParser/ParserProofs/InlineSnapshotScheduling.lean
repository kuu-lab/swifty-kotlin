import Std.Data.HashMap
import Std.Data.HashSet

namespace ParserProofs.InlineSnapshotScheduling

abbrev Symbol := UInt32
abbrev Dependency := Symbol × Bool

private inductive WorkItem where
  | visit (symbol : Symbol)
  | finish (symbol : Symbol)

private def affectedCallers (callers : Std.HashMap Symbol (List Symbol))
    (seeds : List Symbol) : Std.HashSet Symbol := Id.run do
  let mut affected : Std.HashSet Symbol := {}
  let mut pending := seeds
  repeat
    let symbol :: rest := pending | break
    pending := rest
    if !affected.contains symbol then
      affected := affected.insert symbol
      pending := (callers.getD symbol []).foldl (fun work caller => caller :: work) pending
  return affected

def schedule [Monad m] (roots : Array Symbol)
    (dependencies : Symbol → m (Array Dependency)) : m (Array Symbol) := do
  let mut pending := roots.foldr (fun symbol work => WorkItem.visit symbol :: work) []
  let mut visited : Std.HashSet Symbol := {}
  let mut reversePostorder : List Symbol := []
  let mut callers : Std.HashMap Symbol (List Symbol) := {}
  let mut seeds : List Symbol := []
  repeat
    let item :: rest := pending | break
    pending := rest
    match item with
    | .finish symbol => reversePostorder := symbol :: reversePostorder
    | .visit symbol =>
      if !visited.contains symbol then
        visited := visited.insert symbol
        let edges ← dependencies symbol
        for (callee, _) in edges do
          callers := callers.alter callee (fun previous => some (symbol :: previous.getD []))
        if edges.any Prod.snd then
          seeds := symbol :: seeds
        pending := edges.foldr (fun edge work => WorkItem.visit edge.1 :: work) (.finish symbol :: pending)
  let affected := affectedCallers callers seeds
  return (reversePostorder.foldl (fun order symbol =>
    if affected.contains symbol then symbol :: order else order) []).toArray

end ParserProofs.InlineSnapshotScheduling
