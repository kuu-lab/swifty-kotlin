import ParserProofs.CompoundAssignmentScope

namespace ParserProofs.Runtime.CompoundScopeImport

open ParserProofs.CompoundAssignmentScope

structure Input where
  wildcard : UInt8
  hasAlias : UInt8
  aliasMatches : UInt8
  pathNameMatches : UInt8

structure Result where
  eligible : UInt8

-- @describe scalar
def run (input : Input) : Result :=
  ⟨if matchesExplicitImport (input.wildcard != 0) (input.hasAlias != 0)
      (input.aliasMatches != 0) (input.pathNameMatches != 0) then 1 else 0⟩

end ParserProofs.Runtime.CompoundScopeImport
