namespace AbstractActualMemberFlags

inductive Query where
  | expectCount
  | actualCount
  | expectDeclaration
  | expectHasSignature
  | expectName
  | actualName
  | actualDeclaration
  | signaturesMatch
  | inheritAbstract
  deriving DecidableEq

-- Bits 0, 1 and 2 encode a bodyless declaration, external, and KsSymbolName.
def eligibleDeclaration (facts : Nat) : Bool :=
  facts == 1

def inheritFlags [Monad m] (query : Query → Nat → Nat → m Nat)
    (expectClass actualClass expectAbstract actualAbstract : Bool) : m Unit := do
  unless expectClass && actualClass && expectAbstract && actualAbstract do return
  let expectCount ← query .expectCount 0 0
  let actualCount ← query .actualCount 0 0
  for expected in [:expectCount] do
    unless eligibleDeclaration (← query .expectDeclaration expected 0) do continue
    unless (← query .expectHasSignature expected 0) != 0 do continue
    let name ← query .expectName expected 0
    for actual in [:actualCount] do
      unless (← query .actualName expected actual) == name do continue
      unless eligibleDeclaration (← query .actualDeclaration expected actual) do continue
      unless (← query .signaturesMatch expected actual) != 0 do continue
      let _ ← query .inheritAbstract expected actual

private def trace (answer : Query → Nat → Nat → Nat)
    (expectClass actualClass expectAbstract actualAbstract : Bool) : List (Query × Nat × Nat) :=
  ((inheritFlags (m := StateM (List (Query × Nat × Nat))) (fun query expected actual => do
    modify (· ++ [(query, expected, actual)])
    return answer query expected actual)
    expectClass actualClass expectAbstract actualAbstract).run []).2

theorem ineligibleOwnersDoNotQueryMembers [Monad m] (query : Query → Nat → Nat → m Nat)
    (expectClass actualClass expectAbstract actualAbstract : Bool)
    (ineligible : (expectClass && actualClass && expectAbstract && actualAbstract) = false) :
    inheritFlags query expectClass actualClass expectAbstract actualAbstract = pure () := by
  simp [inheritFlags, ineligible]

theorem onlyBodylessNonBridgeDeclarationsQualify :
    (List.range 8).filter eligibleDeclaration = [1] := by decide

theorem ineligibleExpectAndMissingExpectSignatureSkipCandidates :
    trace (fun query expected _ => match query with
      | .expectCount => 2
      | .expectDeclaration => if expected == 0 then 0 else 1
      | .expectHasSignature => 0
      | _ => 1) true true true true =
      [(.expectCount, 0, 0), (.actualCount, 0, 0), (.expectDeclaration, 0, 0),
       (.expectDeclaration, 1, 0), (.expectHasSignature, 1, 0)] := by native_decide

theorem onlyEligibleSameNameSignatureMatchesInherit :
    trace (fun query _ actual => match query with
      | .actualCount => 5
      | .actualName => if actual == 0 then 2 else 1
      | .actualDeclaration => if actual == 1 then 3 else 1
      | .signaturesMatch => if actual == 2 then 0 else 1
      | _ => 1) true true true true =
      [(.expectCount, 0, 0), (.actualCount, 0, 0), (.expectDeclaration, 0, 0),
       (.expectHasSignature, 0, 0), (.expectName, 0, 0), (.actualName, 0, 0),
       (.actualName, 0, 1), (.actualDeclaration, 0, 1), (.actualName, 0, 2),
       (.actualDeclaration, 0, 2), (.signaturesMatch, 0, 2), (.actualName, 0, 3),
       (.actualDeclaration, 0, 3), (.signaturesMatch, 0, 3), (.inheritAbstract, 0, 3),
       (.actualName, 0, 4), (.actualDeclaration, 0, 4), (.signaturesMatch, 0, 4),
       (.inheritAbstract, 0, 4)] := by native_decide

end AbstractActualMemberFlags
