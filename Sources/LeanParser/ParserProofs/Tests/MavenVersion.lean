import ParserProofs.MavenVersion
import Std.Classes.Ord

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
    simp [comparePart, Ordering.then_eq_eq, Std.compare_eq_iff_eq]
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
