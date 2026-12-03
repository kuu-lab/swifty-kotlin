import ParserProofs.DeclarationInvalidation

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
