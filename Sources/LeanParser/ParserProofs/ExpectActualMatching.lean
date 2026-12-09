import Init.Data.List.Sort.Lemmas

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
