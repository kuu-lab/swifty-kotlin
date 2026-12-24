import ParserProofs.MemberCallCandidatePlans

open ParserProofs.MemberCallBinding

private def diamondSupertypes (owner : UInt64) : List UInt64 :=
  if owner == 1 then [2, 3]
  else if owner == 2 then [4]
  else if owner == 3 then [4]
  else []

private def memberCandidate (symbol owner : UInt64) (imported : Bool) : Candidate :=
  { symbol, owner := some owner, imported }

private def extensionCandidate (symbol : UInt64) (imported : Bool)
    (arityMatches subtypeMatches nominalMatches : Bool) : Candidate :=
  { symbol, owner := none, imported, isExtension := true,
    extensionArityMatches := arityMatches,
    extensionSubtypeMatches := subtypeMatches,
    extensionNominalMatches := nominalMatches }

example : bfsOwners diamondSupertypes 1 4 = [1, 2, 3, 4] := by native_decide

example :
    (selectFirstCompatible
      (availableCandidates
        (bfsOwners diamondSupertypes 1 4)
        false false 0
        [memberCandidate 90 4 false])
      (fun _ => true)).map Candidate.symbol = some 90 := by
  native_decide

example :
    (selectFirstCompatible
      (availableCandidates [1] false false 0
        [memberCandidate 30 1 false,
          extensionCandidate 40 true true true false])
      (fun _ => true)).map Candidate.symbol = some 30 := by
  native_decide

example :
    (selectFirstCompatible
      (availableCandidates [1] true false 0
        [memberCandidate 30 1 false,
          extensionCandidate 40 true true true false])
      (fun _ => true)).map Candidate.symbol = some 40 := by
  native_decide

example :
    (selectFirstCompatible
      (availableCandidates [] true true 0
        [extensionCandidate 12 false true false true])
      (fun _ => true)).map Candidate.symbol = some 12 := by
  decide +kernel

example :
    availableCandidates [] true false 0
      [extensionCandidate 12 false true false true] = [] := by
  decide +kernel

example :
    (selectFirstCompatible
      (availableCandidates [1] false false 1
        [memberCandidate 4 1 true,
          memberCandidate 8 1 true,
          memberCandidate 2 1 false])
      (fun symbol => symbol == 8 || symbol == 2)).map Candidate.symbol = some 8 := by
  native_decide
