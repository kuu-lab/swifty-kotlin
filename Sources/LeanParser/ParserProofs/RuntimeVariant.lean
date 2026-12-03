namespace ParserProofs.RuntimeVariant

/-- Attribute classes supplied by Swift. Zero is an omitted attribute; other
values are the exact Gradle values relevant to runtime variant selection. -/
structure RVVariant where
  category : Nat
  usage : Nat
  platform : Nat
  environment : Nat
  elements : Nat

private def rvAt (variants : Array RVVariant) (position : Nat) : RVVariant :=
  (variants[position]?).getD { category := 2, usage := 2, platform := 3, environment := 3, elements := 3 }

/-- Eligibility matches the legacy `runtimeScore`: omitted category defaults to
library, usage must be java-runtime, platform must be Android/JVM or omitted,
and library elements must be jar/aar or omitted (omitted means jar). -/
def rvEligible (variant : RVVariant) : Bool :=
  (variant.category == 0 || variant.category == 1) &&
    variant.usage == 1 &&
    (variant.platform == 0 || variant.platform == 1 || variant.platform == 2) &&
    (variant.elements == 0 || variant.elements == 1 || variant.elements == 2)

/-- Scoring is naturally nonnegative: platform gives 1/2/4 and standard-jvm
subtracts at most one. Android environment adds two; unknown environment is neutral. -/
def rvScore (variant : RVVariant) : Nat :=
  let platform :=
    match variant.platform with
    | 1 => 4
    | 2 => 2
    | _ => 1
  let bonus := if variant.environment == 1 then 2 else 0
  let penalty := if variant.environment == 2 then 1 else 0
  platform + bonus - penalty

private def rvCompare (variants : Array RVVariant) (left right : Nat) : Ordering :=
  compare (rvScore (rvAt variants left)) (rvScore (rvAt variants right))

/-- `position` is an eligible first maximum: no eligible candidate has a larger
score, and no earlier eligible candidate has the same score. -/
def rvFirstMax (variants : Array RVVariant) (pool : List Nat) (position : Nat) : Bool :=
  pool.contains position &&
    pool.all fun other =>
      rvCompare variants other position != .gt &&
        (if other < position then rvCompare variants other position != .eq else true)

def rvPoolPositions (variants : Array RVVariant) : List Nat :=
  (List.range variants.size).filter fun position => rvEligible (rvAt variants position)

def rvSelect (variants : Array RVVariant) : Option Nat :=
  let pool := rvPoolPositions variants
  pool.find? fun position => rvFirstMax variants pool position

theorem rvSelect_iff (variants : Array RVVariant) (position : Nat) :
    rvSelect variants = some position ↔
      rvFirstMax variants (rvPoolPositions variants) position = true ∧
        ∃ before after, rvPoolPositions variants = before ++ position :: after ∧
          ∀ other ∈ before, rvFirstMax variants (rvPoolPositions variants) other = false := by
  simpa [rvSelect] using
    (List.find?_eq_some_iff_append (xs := rvPoolPositions variants)
      (p := fun candidate => rvFirstMax variants (rvPoolPositions variants) candidate)
      (b := position))

theorem rvSelect_eligible {variants : Array RVVariant} {position : Nat}
    (selected : rvSelect variants = some position) :
    rvEligible (rvAt variants position) = true := by
  have specification := (rvSelect_iff variants position).mp selected
  obtain ⟨before, after, poolShape, _⟩ := specification.2
  have member : position ∈ rvPoolPositions variants := by
    rw [poolShape]
    exact List.mem_append.2 (Or.inr List.mem_cons_self)
  simp [rvPoolPositions] at member
  exact member.2

end ParserProofs.RuntimeVariant
