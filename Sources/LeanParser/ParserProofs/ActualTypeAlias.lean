import Std.Data.HashSet
import ParserProofs.GeneratedEnumCodes

namespace ParserProofs.ActualTypeAlias

open ParserProofs.GeneratedEnumCodes

def classKind : UInt8 := UInt8.ofNat symbolKindClass
def aliasKind : UInt8 := UInt8.ofNat symbolKindTypeAlias

structure SymbolInfo where
  kind : UInt8
  isExpect : Bool := false

structure Lookup (m : Type → Type) where
  underlyingClass : UInt32 → m (Option (UInt32 × Bool))
  symbol : UInt32 → m (Option SymbolInfo)
  actual : UInt32 → m (Option UInt32)
  parent : UInt32 → m (Option UInt32)

def targetClass [Monad m] (lookup : Lookup m) (alias : UInt32) : m (Option UInt32) := do
  let mut current := alias
  let mut visited : Std.HashSet UInt32 := {}
  -- Bound the walk by the number of distinct ABI symbol IDs, including IDs loaded on demand.
  for _ in [:4294967296] do
    if visited.contains current then return none
    visited := visited.insert current
    let some (id, true) ← lookup.underlyingClass current | return none
    let some target ← lookup.symbol id | return none
    if target.kind == aliasKind then
      current := id
    else
      if target.isExpect then
        if let some actual ← lookup.actual id then
          if let some actualTarget ← lookup.symbol actual then
            if actualTarget.kind == classKind then return some actual
      return if target.kind == classKind then some id else none
  return none

def memberOwner [Monad m] (lookup : Lookup m) (expectOwner : UInt32) : m (Option UInt32) := do
  let some owner ← lookup.symbol expectOwner | return none
  if !owner.isExpect then return none
  let some actual ← lookup.actual expectOwner | return none
  let some alias ← lookup.symbol actual | return none
  if alias.kind != aliasKind then return none
  targetClass lookup actual

def memberMatches [Monad m] (lookup : Lookup m) (owner : UInt32) (expectedKind : UInt8)
    (member : UInt32) (kind : UInt8) : m Bool := do
  if expectedKind != kind then return false
  return decide ((← lookup.parent member) = some owner)

theorem memberMatches_rejects_different_kind (lookup : Lookup Id) (owner member : UInt32)
    (expectedKind kind : UInt8) (different : expectedKind ≠ kind) :
    memberMatches lookup owner expectedKind member kind = false := by
  simp [memberMatches, bne_iff_ne, different]

theorem memberMatches_checks_parent (lookup : Lookup Id) (owner member : UInt32) (kind : UInt8) :
    memberMatches lookup owner kind member kind = true ↔ lookup.parent member = some owner := by
  simp [memberMatches]
  let parent : Option UInt32 := lookup.parent member
  change decide (parent = some owner) = true ↔ parent = some owner
  exact decide_eq_true_iff

end ParserProofs.ActualTypeAlias
