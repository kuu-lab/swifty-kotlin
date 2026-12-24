import ParserProofs.TypeGraph
import ParserProofs.Runtime.PrimitiveUpperBound
import ParserProofs.PlatformInterop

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

-- A mutual bound cycle may not hide the first matching sibling or prevent a
-- completed no-match traversal. The same symbol also appears as a captured type.
private def cyclicQueries : Queries Id where
  readableCapture := pure
  inspect := fun type => match type with
    | 0 => .intersection [1, 2, 5, 6]
    | 1 => .parameter 10 none
    | 2 => .parameter 10 (some 9)
    | 3 => .parameter 11 none
    | 4 => .nominal 40 14
    | 5 => .nominal 50 15
    | 6 => .nominal 60 16
    | 9 => .nominal 90 17
    | _ => .terminal
  declaredBounds := fun symbol => if symbol == 10 then [3] else [1, 4]
  matchesNominal := fun symbol => symbol == 15 || symbol == 16 || symbol == 17

#guard (firstMatchingNominal cyclicQueries [0] {}).run == some 50
#guard (firstMatchingNominal cyclicQueries [1, 2] {}).run == none

end ParserProofs.Tests.TypeGraph

namespace ParserProofs.Tests.CollectionFallbackElement

open ParserProofs.CollectionFallbackElement

example : select #[.parameter [1, 3], .parameter [0, 2],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

example : select #[.intersection [1, 2], .nominal ⟨false, 1, none, none, none⟩,
    .nominal ⟨false, 1, some 9, none, none⟩] 0 none false = .element 0 := by decide

example : select #[.nominal ⟨true, 2, none, some 9, none⟩] 0 none true = .entry 0 9 := by decide

example : select #[.nominal ⟨true, 2, some 5, some 9, none⟩] 0 none false = .element 0 := by decide

example : select #[.intersection [1, 2], .parameter [0, 3],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

end ParserProofs.Tests.CollectionFallbackElement

namespace ParserProofs.Tests.PrimitiveUpperBound

open ParserProofs.PrimitiveUpperBound

-- Declared bound cycles are valid. Every new parameter starts another
-- structural segment while the global visited symbol set survives.
private def cyclicBounds : Array Node :=
  #[.parameter .nonNull 100 #[1],
    .capture .nonNull 2,
    .parameter .nonNull 101 #[0, 3],
    .primitive ⟨7, .nonNull⟩]

#guard resolve cyclicBounds .arithmetic == some ⟨7, .nonNull⟩
#guard resolve cyclicBounds .value == some ⟨7, .nonNull⟩

-- Visiting an already ambiguous branch must still record its parameter before
-- a sibling considers that symbol. The sibling's unique primitive wins.
private def sharedParameter : Array Node :=
  #[.intersection #[1, 2, 5],
    .intersection #[3, 4, 2],
    .parameter .nonNull 100 #[4],
    .primitive ⟨3, .nonNull⟩,
    .primitive ⟨4, .nonNull⟩,
    .primitive ⟨7, .nonNull⟩]

#guard resolve sharedParameter .arithmetic == some ⟨7, .nonNull⟩
#guard resolve sharedParameter .value == some ⟨7, .nonNull⟩

-- A repeated structural node in different parameter segments is allowed.
-- A cycle entirely within one structural segment is not a valid interned graph.
private def repeatedStructuralNode : Array Node :=
  #[.intersection #[1, 2],
    .parameter .nonNull 100 #[0],
    .primitive ⟨7, .nonNull⟩]

#guard resolve repeatedStructuralNode .arithmetic == some ⟨7, .nonNull⟩

private def malformedCycle : Array Node :=
  #[.intersection #[0, 1], .primitive ⟨7, .nonNull⟩]

#guard resolve malformedCycle .arithmetic == none

open ParserProofs.Runtime.PrimitiveUpperBound in
#guard
  let result := run ⟨#[4, 5, 0, 100, 1, 1, 4, 0, 2, 5, 0, 101, 2, 0, 3, 2, 7, 0], true⟩
  result.status == 2 && result.identity == 7 && result.nullability == .nonNull

end ParserProofs.Tests.PrimitiveUpperBound
