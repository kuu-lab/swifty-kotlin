import ParserProofs.Runtime.MavenRuntime
import ParserProofs.Maven
import ParserProofs.LinkageAndOverridePlans
import ParserProofs.ArtifactCacheLifecyclePlans

section

/- Original module: MavenRequestsToVersion. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.MavenRequests

open ParserProofs.MavenVersion
open ParserProofs.MavenRequests

private def request (parts : List Nat) (strict : Bool := false) : MRRequest :=
  { parts := parts.map Part.number, strict }

-- Without strict requests, the first request that attains the maximum wins.
example : mrSelect #[request [1], request [2], request [2]] = some 1 := by decide

-- A strict request wins even when an ordinary request is newer.
example : mrSelect #[request [2], request [1] true] = some 1 := by decide

-- Multiple strict requests use the first maximum inside the strict subsequence.
example : mrSelect #[request [3], request [1] true, request [2] true, request [2] true] = some 2 := by
  decide

-- Comparison-equal requests keep distinct positions; the first one is selected.
example : mrSelect #[request [1], request [1]] = some 0 := by decide
example : mrSelect #[request [0], request [1], request [1]] = some 1 := by decide

end ParserProofs.Tests.MavenRequests
end

section
namespace ParserProofs.MavenVersion

theorem qualifierRank_unknown (key : List UInt8) (unknown : qualifierRanks.lookup key = none) :
    qualifierRank key = 1 := by
  simp [qualifierRank, unknown]

theorem compareUnknownWords (left right : List UInt8)
    (unknownLeft : qualifierRanks.lookup left = none)
    (unknownRight : qualifierRanks.lookup right = none) :
    comparePart (.word left) (.word right) = compare left right := by
  simp [comparePart, qualifierRank_unknown left unknownLeft, qualifierRank_unknown right unknownRight]

theorem knownQualifierRanks :
    (["dev", "rc", "snapshot", "final", "ga", "release", "sp"].map
      fun word => qualifierRank word.toUTF8.data.toList) = [0, 2, 3, 4, 5, 6, 7] := by
  decide

private theorem comparePart_swap (left right : Part) :
    (comparePart left right).swap = comparePart right left := by
  cases left <;> cases right <;> simp only [comparePart, Ordering.swap_then]
  · exact Nat.compare_swap _ _
  · rfl
  · rfl
  · rw [Nat.compare_swap, ← Std.OrientedOrd.eq_swap]

private theorem comparePart_eq (left right : Part) :
    comparePart left right = .eq ↔ left = right := by
  cases left <;> cases right <;>
    simp [comparePart, Ordering.then_eq_eq]
  exact congrArg qualifierRank

private theorem compareVersion_cons (left right : Part) (leftRest rightRest : List Part) :
    compareVersion (left :: leftRest) (right :: rightRest) =
      (comparePart left right).then (compareVersion leftRest rightRest) := by
  cases order : comparePart left right <;> simp [compareVersion, order, Ordering.then]

theorem compareVersion_swap (left right : List Part) :
    (compareVersion left right).swap = compareVersion right left := by
  induction left generalizing right with
  | nil => cases right <;> simp [compareVersion]
  | cons left leftRest ih =>
    cases right with
    | nil => rfl
    | cons right rightRest =>
      simp only [compareVersion_cons, Ordering.swap_then, comparePart_swap, ih]

/-- Any two spellings with the same normalized parts tie, and no proper prefix ties. -/
theorem compareVersion_eq (left right : List Part) :
    compareVersion left right = .eq ↔ left = right := by
  induction left generalizing right with
  | nil =>
    cases right with
    | nil => simp [compareVersion]
    | cons right _ => cases right <;> simp [compareVersion, compareExtra]
  | cons left leftRest ih =>
    cases right with
    | nil => cases left <;> simp [compareVersion, compareExtra]
    | cons right rightRest =>
      simp [compareVersion_cons, Ordering.then_eq_eq, comparePart_eq, ih]

end ParserProofs.MavenVersion
end

namespace ParserProofs.Tests.MavenCoordinate

open ParserProofs.Runtime.MavenCoordinate

example : run ⟨⟨#[0, 0, 58, 0, 58, 0]⟩⟩ = ⟨true, 2, 4⟩ := by decide +kernel
example : run ⟨⟨#[0, 58, 58, 0]⟩⟩ = ⟨false, 0, 0⟩ := by decide +kernel
example : run ⟨⟨#[0, 58, 0, 58, 0, 58, 0]⟩⟩ = ⟨false, 0, 0⟩ := by decide +kernel

end ParserProofs.Tests.MavenCoordinate

end

section

/- Original module: KlibDependencyOrder. -/

open ParserProofs.KlibDependencyOrder

example :
    plan #[⟨2, #[4, 3, 0, 4, 1]⟩, ⟨3, #[2, 5]⟩, ⟨3, #[6]⟩] 0 (some 1) =
      [3, 9, 1, 6, 0] := by
  native_decide

example :
    plan #[⟨2, #[1, 1]⟩, ⟨1, #[3]⟩] 0 (some 1) = [4, 1, 0] := by
  native_decide

example :
    plan #[⟨2, #[1, 0, 1]⟩] 0 none = [1, 3, 0] := by
  native_decide

end

section

/- Original module: ManagedCachePrune. -/

namespace ParserProofs.Tests.ManagedCachePrune

open ParserProofs.ManagedCachePrune

example : (plan 10 8 [⟨"a", 9, 1⟩, ⟨"b", 10, 8⟩, ⟨"c", 11, 9⟩]).mandatory = [0, 2] := by
  decide

example : (plan 0 3 [⟨"b", 1, 2⟩, ⟨"a", 1, 2⟩, ⟨"c", 0, 2⟩]).lru = [2, 1, 0] := by
  simp +decide [plan, oldestFirst, List.mergeSort]

example : (plan 0 2 [⟨"a", 0, 2⟩]).lru = [] := by
  decide

example :
    (plan 0 1 [⟨"a", 0, 0xffffffffffffffff⟩, ⟨"b", 0, 0xffffffffffffffff⟩]).reclaimBytes =
      0x1fffffffffffffffd := by
  decide

end ParserProofs.Tests.ManagedCachePrune

end
