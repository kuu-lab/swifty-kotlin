namespace ParserProofs.TypeAliasExpansion

inductive EntryDecision where
  | substitute | cycle | depthLimit
  deriving DecidableEq

def enter (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat) : EntryDecision :=
  if visited.contains symbol then .cycle
  else if depth >= limit then .depthLimit
  else .substitute

inductive ActualKind where
  | absent | classType | alias
  deriving DecidableEq

inductive TargetDecision where
  | keep
  | followAlias (makeNullable : Bool)
  | useActualClass
  | followActualAlias (makeNullable : Bool)
  deriving DecidableEq

def target (isAlias isExpect : Bool) (actual : ActualKind) (nullable : Bool) : TargetDecision :=
  if isAlias then .followAlias nullable
  else if isExpect then
    match actual with
    | .classType => .useActualClass
    | .alias => .followActualAlias nullable
    | .absent => .keep
  else .keep

theorem cycle_takes_priority (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat)
    (seen : visited.contains symbol = true) : enter symbol visited depth limit = .cycle := by
  rw [enter, seen]
  rfl

theorem depth_stops_expansion (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat)
    (unseen : visited.contains symbol = false) (exhausted : limit ≤ depth) :
    enter symbol visited depth limit = .depthLimit := by
  rw [enter, unseen]
  simp [exhausted]

theorem within_limit (symbol : UInt64) (visited : Array UInt64) (depth limit : Nat)
    (unseen : visited.contains symbol = false) (allowed : depth < limit) :
    enter symbol visited depth limit = .substitute := by
  rw [enter, unseen]
  simp [Nat.not_le.mpr allowed]

theorem direct_alias_takes_priority (isExpect : Bool) (actual : ActualKind) (nullable : Bool) :
    target true isExpect actual nullable = .followAlias nullable := rfl

theorem actual_alias_preserves_nullable_marker (nullable : Bool) :
    target false true .alias nullable = .followActualAlias nullable := rfl

theorem absent_actual_keeps_type (nullable : Bool) :
    target false true .absent nullable = .keep := rfl

end ParserProofs.TypeAliasExpansion
