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
