namespace ParserProofs.CatchTypeResolution

inductive Lookup where
  | exact
  | scopeRoot
  | member (index : Nat)
  deriving BEq, DecidableEq

inductive Resolution where
  | missingType
  | unresolved
  | resolved
  deriving DecidableEq

def followMembers [Monad m] (lookup : Lookup → m Bool) (index : Nat) : Nat → m Bool
  | 0 => pure true
  | remaining + 1 => do
    if ← lookup (.member index) then
      followMembers lookup (index + 1) remaining
    else
      pure false

def resolve [Monad m] (lookup : Lookup → m Bool) (hasType typeResolved : Bool)
    (pathLength : Nat) : m Resolution :=
  if !hasType then
    pure .missingType
  else if !typeResolved then
    pure .unresolved
  else if pathLength ≤ 1 then
    pure .resolved
  else do
    if ← lookup .exact then
      return .resolved
    if ← lookup .scopeRoot then
      if ← followMembers lookup 1 (pathLength - 1) then
        return .resolved
    return .unresolved

theorem missingTypeSkipsLookup [Monad m] (lookup : Lookup → m Bool) (typeResolved : Bool)
    (pathLength : Nat) : resolve lookup false typeResolved pathLength = pure .missingType := by
  rfl

theorem unresolvedTypeSkipsLookup [Monad m] (lookup : Lookup → m Bool) (pathLength : Nat) :
    resolve lookup true false pathLength = pure .unresolved := by
  rfl

theorem shortNameSkipsLookup [Monad m] (lookup : Lookup → m Bool) :
    resolve lookup true true 1 = pure .resolved := by
  rfl

private def trace (respond : Lookup → Bool) (lookup : Lookup) : StateM (List Lookup) Bool :=
  fun queries => (respond lookup, queries ++ [lookup])

theorem exactMatchSkipsScope :
    (resolve (trace (· == .exact)) true true 3).run [] = (.resolved, [.exact]) := by
  rfl

theorem scopeWalkFindsQualifiedType :
    (resolve (trace (· != .exact)) true true 3).run [] =
      (.resolved, [.exact, .scopeRoot, .member 1, .member 2]) := by
  rfl

theorem missingScopeRejectsShortNameFallback :
    (resolve (trace (fun _ => false)) true true 3).run [] =
      (.unresolved, [.exact, .scopeRoot]) := by
  rfl

theorem missingMemberRejectsShortNameFallback :
    (resolve (trace (· == .scopeRoot)) true true 3).run [] =
      (.unresolved, [.exact, .scopeRoot, .member 1]) := by
  rfl

end ParserProofs.CatchTypeResolution
