import Std.Data.HashMap.Lemmas

set_option warningAsError true

namespace ParserProofs.Runtime.WhereClauseBounds

structure LinkedClauses where
  heads : Std.HashMap UInt64 UInt64 := {}
  next : List UInt64 := []

def headFor (clauses : LinkedClauses) (name : UInt64) : UInt64 :=
  (clauses.heads[name]?).getD 0

def prependClause (clause : UInt64 × Nat) (later : LinkedClauses) : LinkedClauses :=
  ⟨later.heads.insert clause.1 (clause.2 + 1).toUInt64, headFor later clause.1 :: later.next⟩

theorem prependedHead (name : UInt64) (index : Nat) (later : LinkedClauses) :
    headFor (prependClause (name, index) later) name = (index + 1).toUInt64 := by
  simp [headFor, prependClause]

theorem otherHeadUnchanged (name other : UInt64) (index : Nat) (later : LinkedClauses)
    (different : name ≠ other) :
    headFor (prependClause (name, index) later) other = headFor later other := by
  simp [headFor, prependClause, Std.HashMap.getElem?_insert, different]

theorem prependedClausePointsToLaterHead (clause : UInt64 × Nat) (later : LinkedClauses) :
    (prependClause clause later).next = headFor later clause.1 :: later.next := by
  rfl

theorem foldedHeadIsFirstMatch (clauses : List (UInt64 × Nat)) (name : UInt64) :
    headFor (clauses.foldr prependClause {}) name =
      ((clauses.find? (fun clause => clause.1 == name)).map
        (fun clause => (clause.2 + 1).toUInt64)).getD 0 := by
  induction clauses with
  | nil => simp [headFor]
  | cons clause rest ih =>
    obtain ⟨clauseName, index⟩ := clause
    by_cases same : clauseName = name
    · subst clauseName
      simp [prependedHead]
    · simp [otherHeadUnchanged _ _ _ _ same, same, ih]

structure BoundsInput where
  names : Array UInt64
  parameterCount : Nat

structure BoundsResult where
  links : Array UInt64

-- Parameter heads followed by one successor per clause, using one-based clause indices and zero for no link.
-- @describe word
def run (input : BoundsInput) : BoundsResult :=
  let clauseNames := input.names.extract input.parameterCount input.names.size
  let clauses := clauseNames.toList.zipIdx.foldr prependClause {}
  let parameterNames := input.names.extract 0 input.parameterCount
  ⟨parameterNames.map (headFor clauses) ++ clauses.next.toArray⟩

end ParserProofs.Runtime.WhereClauseBounds
