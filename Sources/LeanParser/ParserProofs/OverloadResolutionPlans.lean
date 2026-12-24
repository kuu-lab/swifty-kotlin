import Init.Data.List.Lemmas

section

/- Original module: OverloadInferencePlans. -/

section

set_option warningAsError true

namespace ParserProofs.OnlyInputTypes

inductive Operand where
  | type (id : UInt32)
  | variable (id : UInt32)

def mentions (variableId inferredId : UInt32) : Operand × Operand → Bool
  | (.type ty, .variable v) | (.variable v, .type ty) => v == variableId && ty == inferredId
  | _ => false

def satisfies (required : List (UInt32 × UInt32)) (constraints : List (Operand × Operand)) : Bool :=
  required.all fun (variableId, inferredId) => constraints.any (mentions variableId inferredId)

theorem mentions_swap (variableId inferredId : UInt32) (left right : Operand) :
    mentions variableId inferredId (left, right) = mentions variableId inferredId (right, left) := by
  cases left <;> cases right <;> rfl

theorem satisfies_iff (required : List (UInt32 × UInt32)) (constraints : List (Operand × Operand)) :
    satisfies required constraints = true ↔
      ∀ pair ∈ required,
        (Operand.variable pair.1, Operand.type pair.2) ∈ constraints ∨
        (Operand.type pair.2, Operand.variable pair.1) ∈ constraints := by
  simp only [satisfies, List.all_eq_true, List.any_eq_true]
  constructor
  · intro accepted pair present
    obtain ⟨⟨left, right⟩, member, matched⟩ := accepted pair present
    cases left <;> cases right <;> simp_all [mentions]
  · intro witnessed pair present
    rcases witnessed pair present with forward | backward
    · exact ⟨_, forward, by simp [mentions]⟩
    · exact ⟨_, backward, by simp [mentions]⟩

end ParserProofs.OnlyInputTypes

end

section

namespace ParserProofs.LambdaReturnTypeOverload

inductive StartPlan where
  | resolveContextually | ambiguous | probe
  deriving DecidableEq

def start (blocked annotated unresolvedImplicitParameter inputOnly : Bool)
    (functionParameterCount functionArgumentCount : Nat) : StartPlan :=
  if blocked && (annotated || unresolvedImplicitParameter) then .ambiguous
  else if !inputOnly then .resolveContextually
  else if annotated && (functionParameterCount > 1 || functionArgumentCount > 1) then .ambiguous
  else .probe

inductive ProbePlan where
  | resolveOriginal | resolveViableContextually | ambiguous | refine
  deriving DecidableEq

def afterProbe (viableCount literalCount : Nat)
    (literalIsInputOnly allExternal annotated : Bool) : ProbePlan :=
  if viableCount < 2 then .resolveOriginal
  else if literalCount != 1 || !literalIsInputOnly then .ambiguous
  else if allExternal then .resolveViableContextually
  else if annotated then .refine
  else .ambiguous

inductive RefinementPlan where
  | resolveOriginal
  | resolveCandidate (index : Nat)
  | ambiguous (indices : List Nat)
  deriving DecidableEq

def matchingIndices (hasFunctionArgument : Bool) (mappedReturns : List (Option Bool)) : List Nat :=
  mappedReturns.zipIdx.filterMap fun (mappedReturn, index) =>
    if !hasFunctionArgument || mappedReturn == some true then some index else none

def refine (hasFunctionArgument : Bool) (mappedReturns : List (Option Bool)) : RefinementPlan :=
  match matchingIndices hasFunctionArgument mappedReturns with
  | [] => .resolveOriginal
  | [index] => .resolveCandidate index
  | indices => .ambiguous indices

theorem contextual_resolution_precedes_function_count_checks (parameters arguments : Nat) :
    start false true false false parameters arguments = .resolveContextually := rfl

theorem blocked_implicit_parameter_is_ambiguous (annotated inputOnly : Bool) (parameters arguments : Nat) :
    start true annotated true inputOnly parameters arguments = .ambiguous := by
  cases annotated <;> rfl

theorem original_candidates_used_after_small_probe (literalCount : Nat) (single external annotated : Bool) :
    afterProbe 0 literalCount single external annotated = .resolveOriginal ∧
    afterProbe 1 literalCount single external annotated = .resolveOriginal := by
  exact ⟨rfl, rfl⟩

theorem external_probe_precedes_annotation_check :
    afterProbe 2 1 true true false = .resolveViableContextually := rfl

theorem non_input_only_literal_is_ambiguous :
    afterProbe 2 1 false true true = .ambiguous := rfl

theorem refinement_preserves_candidate_order :
    refine true [none, some true, some false, some true, some true] = .ambiguous [1, 3, 4] := rfl

theorem single_match_resolves_by_original_index :
    refine true [some false, none, some true] = .resolveCandidate 2 := rfl

theorem no_match_uses_original_candidates :
    refine true [none, some false] = .resolveOriginal := rfl

theorem non_function_argument_keeps_viable_candidates :
    refine false [none, some false, some true] = .ambiguous [0, 1, 2] := rfl

end ParserProofs.LambdaReturnTypeOverload

end

end

section

/- Original module: OverloadSelection. -/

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
  grind [activeCandidates]

theorem activeCandidates_mem_iff (candidates : List Candidate) (candidate : Candidate) :
    candidate ∈ activeCandidates candidates ↔
      candidate ∈ candidates ∧ (candidate.lowPriority = false ∨
        ∀ other ∈ candidates, other.lowPriority = true) := by
  simp only [activeCandidates]
  split <;> grind [List.isEmpty_iff, List.filter_eq_nil_iff]

theorem select_noCandidates_iff (facts : Facts) (candidates : List Candidate) :
    select facts candidates = .noCandidates ↔ candidates = [] := by
  grind [select, resolveTie, activeCandidates_eq_nil_iff]

theorem mem_maxima_iff (facts : Facts) (candidates : List Candidate) (candidate : Candidate) :
    candidate ∈ maxima facts candidates ↔
      candidate ∈ candidates ∧ ∀ other ∈ candidates,
        candidate.symbol ≠ other.symbol → facts.atLeastAsSpecific candidate other = true := by
  grind [maxima]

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
  cases maxima facts (tied.filter facts.naturallySatisfied) with
  | nil => grind [onlyCandidate, List.isEmpty_iff]
  | cons first rest => cases rest <;> grind [onlyCandidate, List.isEmpty_iff]

theorem resolveTie_ambiguous_iff (facts : Facts) (tied : List Candidate) :
    resolveTie facts tied = .ambiguous ↔
      naturalWinner facts tied = none ∧ collapseMembers facts tied = none := by
  grind [resolveTie]

theorem select_ambiguous_iff (facts : Facts) (candidates : List Candidate)
    (first second : Candidate) (rest : List Candidate)
    (active : activeCandidates candidates = first :: second :: rest) :
    let winners := maxima facts (first :: second :: rest)
    let tied := tiePool (first :: second :: rest) winners
    select facts candidates = .ambiguous ↔
      onlyCandidate winners = none ∧
      naturalWinner facts tied = none ∧ collapseMembers facts tied = none := by
  grind [select, resolveTie_ambiguous_iff]

private theorem preferredMember_cons (first candidate : Candidate) (rest : List Candidate) :
    preferredMember first (candidate :: rest) =
      preferredMember (if memberRank candidate < memberRank first then candidate else first) rest := rfl

theorem preferredMember_spec (first : Candidate) (rest : List Candidate) :
    preferredMember first rest ∈ first :: rest ∧
      ∀ candidate ∈ first :: rest, memberRank (preferredMember first rest) ≤ memberRank candidate := by
  induction rest generalizing first with
  | nil => simp [preferredMember]
  | cons candidate rest ih =>
    rw [preferredMember_cons]
    split
    · have := (ih candidate).2 candidate List.mem_cons_self
      grind
    · have := (ih first).2 first List.mem_cons_self
      grind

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

end
