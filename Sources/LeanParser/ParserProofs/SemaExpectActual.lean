import Init.Data.List.Sort.Lemmas
import ParserProofs.GeneratedEnumCodes

set_option warningAsError true


-- Original module: ParserProofs.AbstractActualMemberFlags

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
       (.expectDeclaration, 1, 0), (.expectHasSignature, 1, 0)] := by decide +kernel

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
       (.inheritAbstract, 0, 4)] := by decide +kernel

end AbstractActualMemberFlags

-- Original module: ParserProofs.ExpectActualFunctionSignature

namespace ExpectActualFunctionSignature

inductive Check where
  | parameterCount
  | suspend
  | vararg
  | reified
  | classTypeParameterCount
  | ownerTypeParameters
  | bindTypeParameter
  | firstUpperBounds
  | allUpperBounds
  | receiver
  | parameters
  | returnType
  deriving DecidableEq

def matchSignature [Monad m] (check : Check → Nat → m Bool)
    (expectTypeParameters actualTypeParameters : Nat) (deferReturnType : Bool) : m Bool := do
  for shape in [Check.parameterCount, .suspend, .vararg, .reified, .classTypeParameterCount] do
    unless ← check shape 0 do return false
  let _ ← check .ownerTypeParameters 0
  if expectTypeParameters != actualTypeParameters then return false
  for index in List.range expectTypeParameters do
    let _ ← check .bindTypeParameter index
  for types in [Check.firstUpperBounds, .allUpperBounds, .receiver, .parameters] do
    unless ← check types 0 do return false
  if deferReturnType then return true
  check .returnType 0

private def trace (accept : Check → Bool) (expectCount actualCount : Nat) (deferReturnType : Bool) :
    Bool × List (Check × Nat) :=
  (matchSignature (m := StateM (List (Check × Nat))) (fun stage index => do
    modify (· ++ [(stage, index)])
    return accept stage) expectCount actualCount deferReturnType).run []

theorem shapeFailureSkipsOwnerAndTypes :
    trace (· != .vararg) 1 1 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0)]) := by decide

theorem ownerLookupPrecedesCallableArityRejection :
    trace (fun _ => true) 1 2 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0)]) := by decide

theorem boundFailureSkipsReceiverParametersAndReturn :
    trace (· != .allUpperBounds) 2 2 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0), (.bindTypeParameter, 0),
        (.bindTypeParameter, 1), (.firstUpperBounds, 0), (.allUpperBounds, 0)]) := by decide

theorem deferredReturnStillChecksInputs :
    trace (· != .returnType) 0 0 true =
      (true, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0), (.firstUpperBounds, 0),
        (.allUpperBounds, 0), (.receiver, 0), (.parameters, 0)]) := by decide

theorem strictReturnChecksResult :
    trace (· != .returnType) 0 0 false =
      (false, [(.parameterCount, 0), (.suspend, 0), (.vararg, 0), (.reified, 0),
        (.classTypeParameterCount, 0), (.ownerTypeParameters, 0), (.firstUpperBounds, 0),
        (.allUpperBounds, 0), (.receiver, 0), (.parameters, 0), (.returnType, 0)]) := by decide

end ExpectActualFunctionSignature

-- Original module: ParserProofs.ExpectActualMatching


namespace ParserProofs.ExpectActualMatching

structure OrderKey where
  depth : Nat
  symbolID : Nat

def OrderKey.precedes (a b : OrderKey) : Bool :=
  a.depth < b.depth || (a.depth == b.depth && a.symbolID ≤ b.symbolID)

def orderExpects (expects : List (OrderKey × Nat)) : List (OrderKey × Nat) :=
  expects.mergeSort (fun a b => a.1.precedes b.1)

theorem orderExpects_perm (expects : List (OrderKey × Nat)) :
    (orderExpects expects).Perm expects :=
  List.mergeSort_perm _ _

theorem depth_precedes_id {a b : OrderKey} (h : a.depth < b.depth) :
    a.precedes b = true := by
  simp [OrderKey.precedes, h]

theorem equal_depth_uses_id {a b : OrderKey} (h : a.depth = b.depth) :
    a.precedes b = decide (a.symbolID ≤ b.symbolID) := by
  simp [OrderKey.precedes, h]

structure ExpectKind where
  isClass : Bool
  isAnnotationClass : Bool
  isImported : Bool

structure Candidate where
  index : Nat
  symbolID : Nat
  sameKind : Bool
  isTypeAlias : Bool
  isActual : Bool
  isImported : Bool

def isDirectActual (expect : ExpectKind) (candidate : Candidate) : Bool :=
  candidate.isActual && !(expect.isImported && candidate.isImported)

def directKindMatches (expect : ExpectKind) (candidate : Candidate) : Bool :=
  candidate.sameKind || (candidate.isTypeAlias && (expect.isClass || expect.isAnnotationClass))

structure Plan where
  hasDirectActual : Bool
  indices : List Nat

def plan (expect : ExpectKind) (direct aliasMembers : List Candidate) : Plan :=
  let actuals := direct.filter (isDirectActual expect)
  let candidates := (actuals ++ aliasMembers).filter (directKindMatches expect)
  let ordered := candidates.mergeSort (fun a b => a.symbolID ≤ b.symbolID)
  ⟨!actuals.isEmpty, ordered.map Candidate.index⟩

theorem no_imported_direct_pair (expect : ExpectKind) (candidate : Candidate)
    (he : expect.isImported = true) (hc : candidate.isImported = true) :
    isDirectActual expect candidate = false := by
  simp [isDirectActual, he, hc]

theorem alias_member_admitted_without_actual_marker (expect : ExpectKind) :
    (plan expect [] [⟨0, 0, true, false, false, true⟩]).indices = [0] := by
  simp [plan, directKindMatches]

def shouldDiagnoseMissing (commonModule hasDirectActual optionalExpectation : Bool) : Bool :=
  (!commonModule || hasDirectActual) && !optionalExpectation

theorem optional_expectation_suppresses_missing (commonModule hasDirectActual : Bool) :
    shouldDiagnoseMissing commonModule hasDirectActual true = false := by
  simp [shouldDiagnoseMissing]

theorem common_module_uses_direct_actuals (hasDirectActual : Bool) :
    shouldDiagnoseMissing true hasDirectActual false = hasDirectActual := by
  simp [shouldDiagnoseMissing]

end ParserProofs.ExpectActualMatching

-- Original module: ParserProofs.ExpectActualTypeShape

set_option warningAsError true

namespace ParserProofs.ExpectActualTypeShape

def headerSize : Nat := 8
def nodeWidth : Nat := 9
def edgeWidth : Nat := 2

def errorTag : Nat := 0
def unitTag : Nat := 1
def nullableUnitTag : Nat := 2
def platformUnitTag : Nat := 3
def nothingTag : Nat := 4
def anyTag : Nat := 5
def stringTag : Nat := 6
def primitiveTag : Nat := 7
def typeParameterTag : Nat := 8
def classTag : Nat := 9
def functionTag : Nat := 10
def kClassTag : Nat := 11
def intersectionTag : Nat := 12
def typeArgumentsTag : Nat := 13

structure Input where
  words : Array UInt64
  expectNodeCount : Nat
  expectEdgeCount : Nat
  actualNodeCount : Nat
  actualEdgeCount : Nat
  mappingCount : Nat
  nominalCount : Nat
  expectNodeBase : Nat
  expectEdgeBase : Nat
  actualNodeBase : Nat
  actualEdgeBase : Nat
  mappingBase : Nat
  nominalBase : Nat
  expectRoot : Nat
  actualRoot : Nat

private def wordAt (words : Array UInt64) (index : Nat) : Nat :=
  (words.getD index 0).toNat

private def nodeField (input : Input) (isExpect : Bool) (nodeIndex field : Nat) : Nat :=
  let base := if isExpect then input.expectNodeBase else input.actualNodeBase
  wordAt input.words (base + nodeIndex * nodeWidth + field)

private def edgeField (input : Input) (isExpect : Bool) (edgeIndex field : Nat) : Nat :=
  let base := if isExpect then input.expectEdgeBase else input.actualEdgeBase
  wordAt input.words (base + edgeIndex * edgeWidth + field)

private def makeInput (words : Array UInt64) : Option Input :=
  if words.size < headerSize then none else
    let expectNodeCount := wordAt words 0
    let expectEdgeCount := wordAt words 1
    let actualNodeCount := wordAt words 2
    let actualEdgeCount := wordAt words 3
    let mappingCount := wordAt words 4
    let nominalCount := wordAt words 5
    let expectRoot := wordAt words 6
    let actualRoot := wordAt words 7
    let expectNodeBase := headerSize
    let expectEdgeBase := expectNodeBase + expectNodeCount * nodeWidth
    let actualNodeBase := expectEdgeBase + expectEdgeCount * edgeWidth
    let actualEdgeBase := actualNodeBase + actualNodeCount * nodeWidth
    let mappingBase := actualEdgeBase + actualEdgeCount * edgeWidth
    let nominalBase := mappingBase + mappingCount * 2
    let expectedSize := nominalBase + nominalCount * 2
    if expectedSize != words.size || expectNodeCount == 0 || actualNodeCount == 0
        || expectRoot >= expectNodeCount || actualRoot >= actualNodeCount then
      none
    else
      let input : Input := {
        words,
        expectNodeCount,
        expectEdgeCount,
        actualNodeCount,
        actualEdgeCount,
        mappingCount,
        nominalCount,
        expectNodeBase,
        expectEdgeBase,
        actualNodeBase,
        actualEdgeBase,
        mappingBase,
        nominalBase,
        expectRoot,
        actualRoot
      }
      if validSide input true && validSide input false then some input else none

where
  validSide (input : Input) (isExpect : Bool) : Bool := Id.run do
    let nodeCount := if isExpect then input.expectNodeCount else input.actualNodeCount
    let edgeCount := if isExpect then input.expectEdgeCount else input.actualEdgeCount
    for nodeIndex in [0:nodeCount] do
      let tag := nodeField input isExpect nodeIndex 0
      let nullability := nodeField input isExpect nodeIndex 1
      let isSuspend := nodeField input isExpect nodeIndex 3
      let contextCount := nodeField input isExpect nodeIndex 4
      let receiverPresent := nodeField input isExpect nodeIndex 5
      let parameterCount := nodeField input isExpect nodeIndex 6
      let edgeStart := nodeField input isExpect nodeIndex 7
      let childCount := nodeField input isExpect nodeIndex 8
      -- Reject invalid spans before iterating over externally supplied counts.
      -- The header has already bounded edgeCount by the actual input size.
      if tag > typeArgumentsTag || nullability > ParserProofs.GeneratedEnumCodes.nullabilityPlatformType
          || edgeStart + childCount > edgeCount then
        return false
      if tag == primitiveTag && nodeField input isExpect nodeIndex 2 > ParserProofs.GeneratedEnumCodes.primitiveTypeMax then
        return false
      if tag == functionTag && (isSuspend > 1 || receiverPresent > 1
          || childCount != contextCount + receiverPresent + parameterCount + 1) then
        return false
      if tag == kClassTag && childCount != 1 then
        return false
      if tag <= typeParameterTag && childCount != 0 then
        return false
      if tag == classTag || tag == typeArgumentsTag then
        for offset in [0:childCount] do
          if edgeField input isExpect (edgeStart + offset) 0 > 3
              || edgeField input isExpect (edgeStart + offset) 1 >= nodeCount then
            return false
      else
        for offset in [0:childCount] do
          if edgeField input isExpect (edgeStart + offset) 0 != 0
              || edgeField input isExpect (edgeStart + offset) 1 >= nodeCount then
            return false
    return true

private def pairExists (words : Array UInt64) (base count left right : Nat) : Bool :=
  (List.range count).any fun index =>
    wordAt words (base + index * 2) == left && wordAt words (base + index * 2 + 1) == right

private def mappedTypeParameter (input : Input) (symbol : Nat) : Nat := Id.run do
  for index in [0:input.mappingCount] do
    if wordAt input.words (input.mappingBase + index * 2) == symbol then
      return wordAt input.words (input.mappingBase + index * 2 + 1)
  return symbol

def typeShapeMatch (input : Input) (expectIndex actualIndex : Nat) : Nat → Bool
  | 0 => false
  | fuel + 1 => Id.run do
      let expectTag := nodeField input true expectIndex 0
      let actualTag := nodeField input false actualIndex 0
      if expectTag != actualTag then return false
      let expectNullability := nodeField input true expectIndex 1
      let actualNullability := nodeField input false actualIndex 1
      let expectPayload := nodeField input true expectIndex 2
      let actualPayload := nodeField input false actualIndex 2
      let expectEdgeStart := nodeField input true expectIndex 7
      let actualEdgeStart := nodeField input false actualIndex 7
      let expectChildCount := nodeField input true expectIndex 8
      let actualChildCount := nodeField input false actualIndex 8
      match expectTag with
      | 0 | 1 | 2 | 3 => return true
      | 4 | 5 | 6 => return expectNullability == actualNullability
      | 7 =>
        return expectPayload == actualPayload && expectNullability == actualNullability
      | 8 =>
        return mappedTypeParameter input expectPayload == actualPayload
          && expectNullability == actualNullability
      | 9 =>
        if expectNullability != actualNullability
            || !pairExists input.words input.nominalBase input.nominalCount expectPayload actualPayload
            || expectChildCount != actualChildCount then
          return false
        for offset in [0:expectChildCount] do
          let expectProjection := edgeField input true (expectEdgeStart + offset) 0
          let actualProjection := edgeField input false (actualEdgeStart + offset) 0
          if expectProjection != actualProjection then return false
          if expectProjection != 3 then
            let expectChild := edgeField input true (expectEdgeStart + offset) 1
            let actualChild := edgeField input false (actualEdgeStart + offset) 1
            if !typeShapeMatch input expectChild actualChild fuel then return false
        return true
      | 13 =>
        if expectChildCount != actualChildCount then return false
        for offset in [0:expectChildCount] do
          let expectProjection := edgeField input true (expectEdgeStart + offset) 0
          let actualProjection := edgeField input false (actualEdgeStart + offset) 0
          if expectProjection != actualProjection then return false
          if expectProjection != 3 then
            let expectChild := edgeField input true (expectEdgeStart + offset) 1
            let actualChild := edgeField input false (actualEdgeStart + offset) 1
            if !typeShapeMatch input expectChild actualChild fuel then return false
        return true
      | 10 =>
        let expectContextCount := nodeField input true expectIndex 4
        let actualContextCount := nodeField input false actualIndex 4
        let expectReceiverPresent := nodeField input true expectIndex 5
        let actualReceiverPresent := nodeField input false actualIndex 5
        let expectParameterCount := nodeField input true expectIndex 6
        let actualParameterCount := nodeField input false actualIndex 6
        if expectNullability != actualNullability
            || nodeField input true expectIndex 3 != nodeField input false actualIndex 3
            || expectContextCount != actualContextCount
            || expectReceiverPresent != actualReceiverPresent
            || expectParameterCount != actualParameterCount then
          return false
        for offset in [0:expectContextCount] do
          let expectChild := edgeField input true (expectEdgeStart + offset) 1
          let actualChild := edgeField input false (actualEdgeStart + offset) 1
          if !typeShapeMatch input expectChild actualChild fuel then return false
        if expectReceiverPresent == 1 then
          let expectChild := edgeField input true (expectEdgeStart + expectContextCount) 1
          let actualChild := edgeField input false (actualEdgeStart + actualContextCount) 1
          if !typeShapeMatch input expectChild actualChild fuel then return false
        let expectParametersStart := expectEdgeStart + expectContextCount + expectReceiverPresent
        let actualParametersStart := actualEdgeStart + actualContextCount + actualReceiverPresent
        for offset in [0:expectParameterCount] do
          let expectChild := edgeField input true (expectParametersStart + offset) 1
          let actualChild := edgeField input false (actualParametersStart + offset) 1
          if !typeShapeMatch input expectChild actualChild fuel then return false
        let expectReturn := edgeField input true (expectEdgeStart + expectChildCount - 1) 1
        let actualReturn := edgeField input false (actualEdgeStart + actualChildCount - 1) 1
        return typeShapeMatch input expectReturn actualReturn fuel
      | 11 =>
        if expectNullability != actualNullability then return false
        let expectChild := edgeField input true expectEdgeStart 1
        let actualChild := edgeField input false actualEdgeStart 1
        return typeShapeMatch input expectChild actualChild fuel
      | 12 =>
        if expectChildCount != actualChildCount then return false
        for offset in [0:expectChildCount] do
          let expectChild := edgeField input true (expectEdgeStart + offset) 1
          let actualChild := edgeField input false (actualEdgeStart + offset) 1
          if !typeShapeMatch input expectChild actualChild fuel then return false
        return true
      | _ => return false
termination_by fuel => fuel

def matchWords (words : Array UInt64) : Bool :=
  match makeInput words with
  | none => false
  | some input =>
    let fuel := min input.expectNodeCount input.actualNodeCount
    typeShapeMatch input input.expectRoot input.actualRoot (fuel + 1)

end ParserProofs.ExpectActualTypeShape

-- Original module: ParserProofs.OrphanActualDiagnostics

set_option warningAsError true

namespace ParserProofs.OrphanActualDiagnostics

def shouldDiagnose (hasSite bundledStdlib actualParent sameNameExpect : Bool) : Bool :=
  hasSite && !bundledStdlib && !actualParent && !sameNameExpect

theorem shouldDiagnose_iff (hasSite bundledStdlib actualParent sameNameExpect : Bool) :
    shouldDiagnose hasSite bundledStdlib actualParent sameNameExpect = true ↔
      hasSite = true ∧ bundledStdlib = false ∧ actualParent = false ∧ sameNameExpect = false := by
  cases hasSite <;> cases bundledStdlib <;> cases actualParent <;> cases sameNameExpect <;>
    decide

end ParserProofs.OrphanActualDiagnostics
