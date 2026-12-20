import ParserProofs.IncrementalCache

section

/-! ## DeclarationInvalidation -/

namespace ParserProofs.Tests.DeclarationInvalidation

open ParserProofs.DeclarationInvalidation

private def unit (signatureHash bodyHash : Nat) (references : List Nat := []) : DIUnit :=
  { present := true, signatureHash := signatureHash, bodyHash := bodyHash, references := references }

-- 0 is a declaration with no references; 1 directly references 0; 2 references 1.
private def oldUnits : Array DIUnit :=
  #[unit 10 20, unit 11 21 [0], unit 12 22 [1]]

#eval diInvalidated #[unit 10 30, unit 11 21 [0], unit 12 22 [1]] oldUnits == [0]
#eval diInvalidated #[unit 10 20, unit 11 21 [], unit 12 22 [1]] oldUnits == [1]
#eval diInvalidated #[unit 90 20, unit 11 21 [0], unit 12 22 [1]] oldUnits == [0, 1]
#eval diInvalidated oldUnits oldUnits == []

-- Added declarations are invalid by themselves.
#eval diInvalidated (oldUnits.push (unit 13 23)) (oldUnits.push diAbsent) == [3]

-- Removal of 0 rebuilds its old direct dependent 1, but not transitively 2.
private def removedZeroCurrent : Array DIUnit :=
  #[diAbsent, unit 11 21 [], unit 12 22 [1]]

#eval diInvalidated removedZeroCurrent oldUnits == [1]

-- If caller and callee were both removed, no current declaration is invalid.
private def bothRemovedOld : Array DIUnit :=
  #[unit 10 20, unit 11 21 [0], unit 12 22 []]
private def removedBothCurrent : Array DIUnit :=
  #[diAbsent, diAbsent, unit 12 22 []]

#eval diInvalidated removedBothCurrent bothRemovedOld == []

end ParserProofs.Tests.DeclarationInvalidation

end

section

/-! ## DependencyRecompilation -/

namespace ParserProofs.Tests.DependencyRecompilation

open ParserProofs.DependencyRecompilation

private def file (provided depended : List Nat) (package : Option Nat := none)
    (wildcards : List Nat := []) : DGFile :=
  { provided := provided, depended := depended, package := package, wildcards := wildcards }

-- a provides S0, b depends on S0 and provides S1, c depends on S1.
private def chainFiles : Array DGFile :=
  #[file [0] [], file [1] [0], file [] [1], file [] []]

#eval dgAffectedPositions chainFiles 2 1 [0] #[0, 1, 2, 3] == [0, 1, 2]
#eval dgAffectedPositions chainFiles 2 1 [] #[0, 1, 2, 3] == []

-- Package wildcard imports follow provider package dependencies.
private def wildcardFiles : Array DGFile :=
  #[file [] [] (some 1), file [] [] none [1], file [] []]

#eval dgAffectedPositions wildcardFiles 0 2 [0] #[0, 1, 2] == [0, 1]

-- Empty-package wildcard users are seeds for every non-empty change.
private def emptyWildcardFiles : Array DGFile :=
  #[file [] [] (some 1), file [] [] none [0], file [] []]

#eval dgAffectedPositions emptyWildcardFiles 0 2 [0] #[0, 1, 2] == [0, 1]

-- A changed file missing from allFiles still contributes its provided symbols.
private def missingChangedFiles : Array DGFile :=
  #[file [] [0], file [] [], file [0] []]

#eval dgAffectedPositions missingChangedFiles 1 1 [2] #[0, 1] == [0]

-- Files missing from allFiles do not act as reverse dependents. Here missing
-- file 2 would propagate S1 if it were incorrectly considered affected.
private def missingDependentFiles : Array DGFile :=
  #[file [0] [], file [] [1], file [1] [0]]

#eval dgAffectedPositions missingDependentFiles 2 1 [0] #[0, 1] == [0]

-- Cycles are bounded by the reachability marker set.
private def cyclicFiles : Array DGFile :=
  #[file [0] [1], file [1] [0]]

#eval dgAffectedPositions cyclicFiles 2 1 [0] #[0, 1] == [0, 1]

end ParserProofs.Tests.DependencyRecompilation

end
