/-! Token-boundary and nullable-suffix decisions for Kotlin type references. -/

/-!
# Named type segment boundary scan (KUU-4794)

Models the boundary decisions of `parseNamedTypeOnly` in
`TypeRefParserCore.swift`: the first name segment, optional type arguments
belonging to the immediately preceding segment, the `.`-separated qualified
path loop, and the nullable `?` suffix.

Type-argument parsing itself is recursive host logic and stays in Swift;
its consumed width at each `<` position is supplied as an oracle paired with
each token class. `identifier(...)` acceptance also stays host-side and is
folded into the token classification (class 1 = name token).

Token classes:
- 0: other
- 1: name token (identifier accepted under the active options)
- 2: `.` (dot)
- 3: `<` (lessThan — the paired width is the type-args consumption including
  the `<` itself, or 0 when no valid type arguments start here)
- 4: `?` (question)

The scan succeeds iff position 0 is a name token. On success `consumed` is the
number of tokens the whole named type occupies, matching the original `next`.
-/

namespace ParserProofs

structure NTScanOutcome where
  success : Bool
  consumed : Nat
  nullable : Bool
  segments : Nat
  deriving Repr, DecidableEq

/-- Fuel-based forward scan. `pos` counts tokens consumed so far.
    Mirrors the original exactly: after the mandatory first name, one optional
    type-argument group; then a loop of `.`+name pairs each with an optional
    type-argument group; then at most one `?`. -/
def ntScanAux : Nat → List (Nat × Nat) → Nat → Nat → NTScanOutcome
  | 0, _, pos, segs =>
      { success := false, consumed := pos, nullable := false, segments := segs }
  | fuel + 1, toks, pos, segs =>
      if segs == 0 then
        match toks with
        | [] => { success := false, consumed := pos, nullable := false, segments := 0 }
        | (c, _) :: rest =>
          if c != 1 then
            { success := false, consumed := pos, nullable := false, segments := 0 }
          else
            ntScanAux fuel rest (pos + 1) 1
      else
        match toks with
        | [] =>
          { success := true, consumed := pos, nullable := false, segments := segs }
        | (c, w) :: rest =>
          if c == 3 && w > 0 then
            let extra := w - 1
            if extra == 0 then
              ntScanAux fuel rest (pos + 1) segs
            else
              ntScanAux fuel (rest.drop extra) (pos + 1 + extra) segs
          else if c == 2 then
            match rest with
            | [] =>
              { success := true, consumed := pos, nullable := false, segments := segs }
            | (c2, _) :: rest2 =>
              if c2 == 1 then
                ntScanAux fuel rest2 (pos + 2) (segs + 1)
              else
                { success := true, consumed := pos, nullable := false, segments := segs }
          else if c == 4 then
            { success := true, consumed := pos + 1, nullable := true, segments := segs }
          else
            { success := true, consumed := pos, nullable := false, segments := segs }
  termination_by fuel => fuel

/-- Entry point: scan `tokens` (class, typeArgsWidth pairs) from position 0. -/
def ntScan (tokens : List (Nat × Nat)) : NTScanOutcome :=
  ntScanAux (tokens.length + 1) tokens 0 0

end ParserProofs

section
set_option warningAsError true

namespace ParserProofs.NullableTypeRef

inductive LeafKind where
  | missing
  | nullableType
  | intersection
  deriving DecidableEq

inductive LeafAction where
  | reject
  | reuseRoot
  | reuseLeaf
  | replaceLeaf
  deriving DecidableEq

structure Modifiers where
  grouped : Bool
  nullable : Bool
  isSuspend : Bool
  hasContextReceivers : Bool

def leafAction (modifiers : Modifiers) (kind : LeafKind) (annotationDepth : Nat)
    (innerNullable : Bool) : LeafAction :=
  if modifiers.grouped && !modifiers.nullable && !modifiers.isSuspend &&
      !modifiers.hasContextReceivers then
    if kind == .missing && annotationDepth == 0 then .reject else .reuseRoot
  else match kind with
    | .missing => if modifiers.grouped then .reject else .reuseLeaf
    | .intersection =>
      if modifiers.grouped && modifiers.nullable then .reject else .reuseLeaf
    | .nullableType =>
      if !modifiers.grouped && innerNullable then .reuseLeaf else .replaceLeaf

def annotationOrder (action : LeafAction) (depth : Nat) : List Nat :=
  match action with
  | .reject | .reuseRoot => []
  | .reuseLeaf | .replaceLeaf => (List.range depth).reverse

theorem nullable_variant_reuses_leaf (depth : Nat) :
    leafAction ⟨false, true, false, false⟩ .nullableType depth true = .reuseLeaf ∧
    leafAction ⟨false, true, false, false⟩ .intersection depth false = .reuseLeaf ∧
    leafAction ⟨false, true, false, false⟩ .missing depth false = .reuseLeaf := by
  simp [leafAction]

theorem nullable_group_decisions (depth : Nat) (innerNullable : Bool) :
    leafAction ⟨true, true, false, false⟩ .nullableType depth innerNullable = .replaceLeaf ∧
    leafAction ⟨true, true, false, false⟩ .intersection depth innerNullable = .reject ∧
    leafAction ⟨true, false, false, false⟩ .nullableType depth innerNullable = .reuseRoot := by
  simp [leafAction]

theorem rewraps_innermost_first (depth : Nat) :
    annotationOrder .reuseLeaf (depth + 1) = depth :: annotationOrder .reuseLeaf depth ∧
    annotationOrder .replaceLeaf (depth + 1) = depth :: annotationOrder .replaceLeaf depth := by
  simp [annotationOrder, List.range_succ]

end ParserProofs.NullableTypeRef
end
