import Init.Data.List.Lemmas

set_option warningAsError true

namespace ParserProofs.OverloadSelection

structure Candidate where
  index : Nat
  symbol : UInt32
  lowPriority : Bool := false
  synthetic : Bool := false
  deriving DecidableEq

structure Facts where
  atLeastAsSpecific : Candidate → Candidate → Bool
  naturallySatisfied : Candidate → Bool
  collapsibleMember : Candidate → Bool
  equivalentParameters : Candidate → Candidate → Bool

inductive ParameterKind where
  | other
  | typeParameter
  | function
  deriving DecidableEq

inductive ParameterPreference where
  | neutral
  | left
  | right
  | incompatible
  deriving DecidableEq

def declaredParameterPreference (identical : Bool) (left right : ParameterKind) : ParameterPreference :=
  if identical then .neutral
  else match left, right with
    | .typeParameter, .typeParameter => .neutral
    | .typeParameter, _ => .right
    | _, .typeParameter => .left
    | _, _ => .incompatible

def functionArgumentPreference (left right : ParameterKind) : ParameterPreference :=
  match left, right with
  | .function, .typeParameter => .left
  | .typeParameter, .function => .right
  | _, _ => .neutral

def combinePreference (earlier current : ParameterPreference) : ParameterPreference :=
  match earlier, current with
  | .neutral, preference | preference, .neutral => preference
  | .left, .left => .left
  | .right, .right => .right
  | _, _ => .incompatible

def parameterPreference (count : Nat) (query : Nat → ParameterPreference) : ParameterPreference := Id.run do
  let mut preference := ParameterPreference.neutral
  for position in [:count] do
    preference := combinePreference preference (query position)
    if preference == .incompatible then return .incompatible
  return preference

structure SpecificityFacts where
  adaptation : Unit → Option Bool
  declaredParameters : Unit → ParameterPreference
  strictlyBetterParameters : Unit → Bool
  equivalentParameters : Unit → Bool
  functionArguments : Unit → ParameterPreference
  equivalentParameterTieBreak : Unit → Bool

def atLeastAsSpecific (facts : SpecificityFacts) : Bool :=
  match facts.adaptation () with
  | some preferred => preferred
  | none =>
    let declared := facts.declaredParameters ()
    if declared == .right then false
    else
      declared == .left || facts.strictlyBetterParameters () ||
        (facts.equivalentParameters () &&
          (facts.functionArguments () == .left || facts.equivalentParameterTieBreak ()))

theorem conflictingPreferences :
    combinePreference .left .right = .incompatible ∧
    combinePreference .right .left = .incompatible := by
  decide

theorem rightDeclaredPreferenceBlocksSpecificity (facts : SpecificityFacts)
    (noAdaptation : facts.adaptation () = none)
    (preferRight : facts.declaredParameters () = .right) :
    atLeastAsSpecific facts = false := by
  simp [atLeastAsSpecific, noAdaptation, preferRight]

theorem functionArgumentsRequireEquivalentParameters (facts : SpecificityFacts)
    (noAdaptation : facts.adaptation () = none)
    (noDeclaredPreference : facts.declaredParameters () = .neutral)
    (noStrictPreference : facts.strictlyBetterParameters () = false)
    (notEquivalent : facts.equivalentParameters () = false) :
    atLeastAsSpecific facts = false := by
  simp [atLeastAsSpecific, noAdaptation, noDeclaredPreference, noStrictPreference, notEquivalent]

inductive Decision where
  | noCandidates
  | winner (candidate : Candidate)
  | ambiguous
  deriving DecidableEq

def activeCandidates (candidates : List Candidate) : List Candidate :=
  let regular := candidates.filter (!·.lowPriority)
  if regular.isEmpty then candidates else regular

-- Keep duplicate candidate records but skip comparisons within the same symbol.
def maxima (facts : Facts) (candidates : List Candidate) : List Candidate :=
  candidates.filter fun candidate =>
    candidates.all fun other =>
      candidate.symbol == other.symbol || facts.atLeastAsSpecific candidate other

def onlyCandidate : List Candidate → Option Candidate
  | [candidate] => some candidate
  | _ => none

def tiePool (candidates winners : List Candidate) : List Candidate :=
  -- Incomparable candidates can leave the set of maxima empty.
  if winners.isEmpty then candidates else winners

def naturalWinner (facts : Facts) (tied : List Candidate) : Option Candidate :=
  -- A candidate can be applicable only after its argument was re-inferred.
  let natural := tied.filter facts.naturallySatisfied
  if natural.isEmpty || natural.length == tied.length then none
  else onlyCandidate (maxima facts natural)

def collapseEligible (facts : Facts) (tied : List Candidate) : Bool :=
  -- Multiple inheritance paths may reach equivalent nominal members.
  tied.all facts.collapsibleMember &&
    tied.all fun left => tied.all fun right =>
      left.symbol == right.symbol || facts.equivalentParameters left right

-- The symbol key preserves Swift's signed order. Synthetic members come last.
def memberRank (candidate : Candidate) : Nat :=
  candidate.symbol.toNat + if candidate.synthetic then UInt32.size else 0

def preferredMember (first : Candidate) (rest : List Candidate) : Candidate :=
  rest.foldl (fun best candidate =>
    if memberRank candidate < memberRank best then candidate else best) first

def collapseMembers (facts : Facts) : List Candidate → Option Candidate
  | first :: second :: rest =>
    if collapseEligible facts (first :: second :: rest) then
      some (preferredMember first (second :: rest))
    else none
  | _ => none

def resolveTie (facts : Facts) (tied : List Candidate) : Decision :=
  match naturalWinner facts tied with
  | some candidate => .winner candidate
  | none =>
    match collapseMembers facts tied with
    | some candidate => .winner candidate
    | none => .ambiguous

def select (facts : Facts) (candidates : List Candidate) : Decision :=
  match activeCandidates candidates with
  | [] => .noCandidates
  | [candidate] => .winner candidate
  | first :: second :: rest =>
    let active := first :: second :: rest
    let winners := maxima facts active
    match onlyCandidate winners with
    | some candidate => .winner candidate
    | none => resolveTie facts (tiePool active winners)

theorem activeCandidates_eq_nil_iff (candidates : List Candidate) :
    activeCandidates candidates = [] ↔ candidates = [] := by
  simp only [activeCandidates]
  split
  · rfl
  · rename_i nonempty
    constructor
    · intro empty
      simp [empty] at nonempty
    · rintro rfl
      simp at nonempty

theorem activeCandidates_mem_iff (candidates : List Candidate) (candidate : Candidate) :
    candidate ∈ activeCandidates candidates ↔
      candidate ∈ candidates ∧ (candidate.lowPriority = false ∨
        ∀ other ∈ candidates, other.lowPriority = true) := by
  simp only [activeCandidates]
  split <;> rename_i h
  · simp [List.isEmpty_iff, List.filter_eq_nil_iff] at h
    exact ⟨fun mem => ⟨mem, Or.inr h⟩, And.left⟩
  · simp [List.isEmpty_iff, List.filter_eq_nil_iff] at h
    obtain ⟨regular, mem, regularPriority⟩ := h
    have notAllLow : ¬∀ other ∈ candidates, other.lowPriority = true := by
      intro allLow
      simpa [regularPriority] using allLow regular mem
    simp [notAllLow]

theorem select_noCandidates_iff (facts : Facts) (candidates : List Candidate) :
    select facts candidates = .noCandidates ↔ candidates = [] := by
  rw [← activeCandidates_eq_nil_iff candidates]
  unfold select
  split
  · simp_all
  · simp_all
  · dsimp only
    split
    · simp_all
    · unfold resolveTie
      split
      · simp_all
      · split <;> simp_all

theorem mem_maxima_iff (facts : Facts) (candidates : List Candidate) (candidate : Candidate) :
    candidate ∈ maxima facts candidates ↔
      candidate ∈ candidates ∧ ∀ other ∈ candidates,
        candidate.symbol ≠ other.symbol → facts.atLeastAsSpecific candidate other = true := by
  simp only [maxima, List.mem_filter, List.all_eq_true, Bool.or_eq_true, beq_iff_eq]
  constructor
  · rintro ⟨mem, all⟩
    exact ⟨mem, fun other inList different => (all other inList).resolve_left different⟩
  · rintro ⟨mem, all⟩
    refine ⟨mem, fun other inList => ?_⟩
    by_cases same : candidate.symbol = other.symbol
    · exact Or.inl same
    · exact Or.inr (all other inList same)

theorem unique_maximum_wins (facts : Facts) (candidates : List Candidate)
    (first second winner : Candidate) (rest : List Candidate)
    (active : activeCandidates candidates = first :: second :: rest)
    (unique : maxima facts (first :: second :: rest) = [winner]) :
    select facts candidates = .winner winner := by
  simp [select, active, unique, onlyCandidate]

theorem natural_winner_precedes_collapse (facts : Facts) (tied : List Candidate)
    (winner : Candidate) (natural : naturalWinner facts tied = some winner) :
    resolveTie facts tied = .winner winner := by
  simp [resolveTie, natural]

theorem collapse_wins_after_natural_tie (facts : Facts) (tied : List Candidate)
    (winner : Candidate) (noNaturalWinner : naturalWinner facts tied = none)
    (collapsed : collapseMembers facts tied = some winner) :
    resolveTie facts tied = .winner winner := by
  simp [resolveTie, noNaturalWinner, collapsed]

theorem naturalWinner_eq_some_iff (facts : Facts) (tied : List Candidate)
    (winner : Candidate) :
    let natural := tied.filter facts.naturallySatisfied
    naturalWinner facts tied = some winner ↔
      natural ≠ [] ∧ natural.length ≠ tied.length ∧ maxima facts natural = [winner] := by
  unfold naturalWinner
  dsimp only
  split
  · rename_i h
    simp only [Bool.or_eq_true, List.isEmpty_iff, beq_iff_eq] at h
    rcases h with empty | sameLength <;> simp [*]
  · rename_i h
    simp only [Bool.or_eq_true, List.isEmpty_iff, beq_iff_eq, not_or] at h
    cases maxima facts (tied.filter facts.naturallySatisfied) with
    | nil => simp [onlyCandidate, h]
    | cons first rest => cases rest <;> simp [onlyCandidate, h]

theorem resolveTie_ambiguous_iff (facts : Facts) (tied : List Candidate) :
    resolveTie facts tied = .ambiguous ↔
      naturalWinner facts tied = none ∧ collapseMembers facts tied = none := by
  unfold resolveTie
  split
  · simp_all
  · split <;> simp_all

theorem select_ambiguous_iff (facts : Facts) (candidates : List Candidate)
    (first second : Candidate) (rest : List Candidate)
    (active : activeCandidates candidates = first :: second :: rest) :
    let winners := maxima facts (first :: second :: rest)
    let tied := tiePool (first :: second :: rest) winners
    select facts candidates = .ambiguous ↔
      onlyCandidate winners = none ∧
      naturalWinner facts tied = none ∧ collapseMembers facts tied = none := by
  simp only [select, active]
  split
  · simp_all
  · simp_all [resolveTie_ambiguous_iff]

theorem preferredMember_spec (first : Candidate) (rest : List Candidate) :
    preferredMember first rest ∈ first :: rest ∧
      ∀ candidate ∈ first :: rest, memberRank (preferredMember first rest) ≤ memberRank candidate := by
  induction rest generalizing first with
  | nil => simp [preferredMember]
  | cons candidate rest ih =>
    simp only [preferredMember, List.foldl_cons]
    change let best := if memberRank candidate < memberRank first then candidate else first
           preferredMember best rest ∈ first :: candidate :: rest ∧
             ∀ other ∈ first :: candidate :: rest, memberRank (preferredMember best rest) ≤ memberRank other
    dsimp only
    split
    · rename_i better
      obtain ⟨mem, minimal⟩ := ih candidate
      refine ⟨List.mem_cons_of_mem _ mem, ?_⟩
      intro other present
      rcases List.mem_cons.mp present with rfl | remaining
      · exact Nat.le_trans (minimal candidate (by simp)) (Nat.le_of_lt better)
      · exact minimal other remaining
    · rename_i noBetter
      obtain ⟨mem, minimal⟩ := ih first
      refine ⟨?_, ?_⟩
      · simpa only [List.mem_cons] using Or.imp_right (fun h => Or.inr h) (List.mem_cons.mp mem)
      · intro other present
        rcases List.mem_cons.mp present with rfl | remaining
        · exact minimal other (by simp)
        rcases List.mem_cons.mp remaining with rfl | tail
        · exact Nat.le_trans (minimal first (by simp)) (Nat.le_of_not_gt noBetter)
        · exact minimal other (List.mem_cons_of_mem _ tail)

theorem nonSynthetic_precedes_synthetic (regular synthetic : Candidate)
    (regularFlag : regular.synthetic = false) (syntheticFlag : synthetic.synthetic = true) :
    memberRank regular < memberRank synthetic := by
  have bound := UInt32.toNat_lt_size regular.symbol
  simp [memberRank, regularFlag, syntheticFlag]
  omega

theorem symbol_breaks_equal_synthetic_rank (left right : Candidate)
    (sameFlag : left.synthetic = right.synthetic) :
    memberRank left < memberRank right ↔ left.symbol.toNat < right.symbol.toNat := by
  simp [memberRank, sameFlag]

end ParserProofs.OverloadSelection
