/-!
# Innermost expression search (KUU-4943)

Models `ASTExpressionRangeIndex.innermostExpr(at:in:)` in
`CompilerCore/AST/ASTArena.swift`: among the entries whose start is at or
before the query offset and whose end is at or after it, pick the narrowest;
ties keep the smallest expression ID.

`ieSpec` is the order-independent full-scan specification. `ieScan` mirrors
the production algorithm (upper-bound binary search over the start-sorted
entries, then a reverse scan of the prefix). `ParserProofs.Tests` checks
their agreement on concrete instances.
-/

namespace ParserProofs

structure IEEntry where
  startPos : Nat
  endPos : Nat
  id : Nat
  deriving Repr

def IEEntry.width (e : IEEntry) : Nat := e.endPos - e.startPos

def iePick (best : Option (Nat × Nat)) (e : IEEntry) : Option (Nat × Nat) :=
  match best with
  | none => some (e.width, e.id)
  | some (bw, bid) =>
    if e.width < bw || (e.width == bw && e.id < bid) then
      some (e.width, e.id)
    else best

/-- Order-independent specification: narrowest containing range, ties by
    smallest expression ID. -/
def ieSpec (entries : List IEEntry) (offset : Nat) : Option Nat :=
  let containing := entries.filter (fun e => e.startPos <= offset && offset <= e.endPos)
  (containing.foldl iePick none).map Prod.snd

/-- Upper bound: count of entries with `startPos ≤ offset`. Fuel is the
    array size; each step halves the interval so fuel never runs out first. -/
def ieUpperBoundAux (arr : Array IEEntry) (offset lo hi fuel : Nat) : Nat :=
  match fuel with
  | 0 => lo
  | fuel' + 1 =>
    if lo < hi then
      let mid := (lo + hi) / 2
      if (arr[mid]?.getD ⟨0, 0, 0⟩).startPos <= offset then
        ieUpperBoundAux arr offset (mid + 1) hi fuel'
      else
        ieUpperBoundAux arr offset lo mid fuel'
    else lo

/-- Reverse scan of the prefix `entries[..<bound]` with the original's
    width/id comparison. -/
def ieReverseScan : List IEEntry → Nat → Option (Nat × Nat) → Option (Nat × Nat)
  | [], _, best => best
  | e :: rest, offset, best =>
    -- iterating backwards: rest holds the earlier entries
    let best' := if offset <= e.endPos then iePick best e else best
    ieReverseScan rest offset best'

/-- Production-equivalent scan: binary search for the start upper bound,
    then scan the prefix in reverse. -/
def ieScan (arr : Array IEEntry) (offset : Nat) : Option Nat :=
  let bound := ieUpperBoundAux arr offset 0 arr.size arr.size
  let pfx := (arr.toList.take bound).reverse
  (ieReverseScan pfx offset none).map Prod.snd

end ParserProofs
