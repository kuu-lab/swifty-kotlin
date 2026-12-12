import ParserProofs.TypeGraph

namespace ParserProofs.Tests.TypeGraph

open ParserProofs.TypeGraph

private inductive Query where
  | capture (type : UInt32)
  | inspect (type : UInt32)
  | bounds (symbol : UInt32)
  | nominal (symbol : UInt32)
  deriving DecidableEq

private def log (query : Query) (answer : α) : StateM (List Query) α := do
  modify (query :: ·)
  return answer

private def queries : Queries (StateM (List Query)) where
  readableCapture := fun type => log (.capture type) (if type == 3 then 4 else type)
  inspect := fun type => log (.inspect type) (match type with
    | 0 => .parameter 10 none
    | 1 => .intersection [2, 3, 7, 8]
    | 2 => .parameter 10 (some 9)
    | 4 => .parameter 11 (some 5)
    | 5 => .nominal 50 12
    | 7 => .nominal 70 13
    | 8 => .nominal 80 14
    | _ => .terminal)
  declaredBounds := fun symbol => log (.bounds symbol) [1, 9]
  matchesNominal := fun symbol => log (.nominal symbol) (symbol != 12)

theorem findsFirstMatchWithOnlyNecessaryQueries :
    let run := (firstMatchingNominal queries [0] {}).run []
    run.1 = some 70 ∧ run.2.reverse = [
      .capture 0, .inspect 0, .bounds 10,
      .capture 1, .inspect 1, .capture 2, .inspect 2,
      .capture 3, .inspect 4, .capture 5, .inspect 5, .nominal 12,
      .capture 7, .inspect 7, .nominal 13
    ] := by
  native_decide

end ParserProofs.Tests.TypeGraph
