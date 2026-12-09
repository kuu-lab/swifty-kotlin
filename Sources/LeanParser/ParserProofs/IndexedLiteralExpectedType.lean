set_option warningAsError true

-- Pure rules for integer literal expected-type selection in indexed access.
--
-- Mirrors the two adaptations in LocalDeclTypeChecker+IndexedAccessAndAssign:
-- the contextual adaptation of a bare or signed integer literal index to the
-- sole shape-matching get()/set() candidate's non-Int integer primitive
-- parameter, and the source-element adaptation of an integer literal written
-- through a direct unchecked Array<Any> view.

namespace ParserProofs.IndexedLiteralExpectedType

/-- Primitive kinds in the declaration order of Swift's PrimitiveType enum. -/
inductive PrimitiveKind where
  | boolean | char | int | long | float | double | uint | ulong | ubyte | ushort | byte | short
  deriving DecidableEq, Repr

/-- One-based wire tag for a primitive kind; zero is reserved for the
    absent or non-primitive fact. -/
def PrimitiveKind.tag : PrimitiveKind → Nat
  | .boolean => 1 | .char => 2 | .int => 3 | .long => 4 | .float => 5 | .double => 6
  | .uint => 7 | .ulong => 8 | .ubyte => 9 | .ushort => 10 | .byte => 11 | .short => 12

def PrimitiveKind.ofTag : Nat → Option PrimitiveKind
  | 1 => some .boolean | 2 => some .char | 3 => some .int | 4 => some .long
  | 5 => some .float | 6 => some .double | 7 => some .uint | 8 => some .ulong
  | 9 => some .ubyte | 10 => some .ushort | 11 => some .byte | 12 => some .short
  | _ => none

theorem PrimitiveKind.ofTag_tag (primitive : PrimitiveKind) :
    PrimitiveKind.ofTag primitive.tag = some primitive := by
  cases primitive <;> rfl

theorem PrimitiveKind.tag_injective (a b : PrimitiveKind) (h : a.tag = b.tag) : a = b := by
  cases a <;> cases b <;> first | rfl | simp_all [tag]

/-- Per-candidate facts extracted from the semantic model: whether the
    candidate carries a function signature, how many parameters the signature
    declares, and the primitive kind of the non-nullable parameter type at the
    indexed position when that position is in range and primitive. -/
structure CandidateFacts where
  hasSignature : Bool
  paramCount : Nat
  primitive : Option PrimitiveKind
  deriving DecidableEq, Repr

/-- A candidate shapes the literal adaptation only when its signature is
    available and the indexed position names one of its parameters. -/
def eligible (parameterIndex : Nat) (candidate : CandidateFacts) : Bool :=
  candidate.hasSignature && parameterIndex < candidate.paramCount

/-- Non-Int integer primitives whose sole-candidate parameter type narrows a
    contextual integer literal index. Int itself is absent because the literal
    already defaults to it, and the remaining primitives never steer the
    adaptation. -/
def contextualNarrows : PrimitiveKind → Bool
  | .long | .uint | .ulong | .byte | .short => true
  | _ => false

/-- Source element primitives whose array type contextualizes an integer
    literal written through a direct unchecked Array view. -/
def viewNarrows : PrimitiveKind → Bool
  | .byte | .short | .int | .long => true
  | _ => false

/-- The literal index adapts to the single eligible candidate's parameter
    primitive when that primitive belongs to the narrowing set; zero or
    several eligible candidates, a non-primitive parameter, and a non-literal
    index all leave the literal at its default type. -/
def contextualExpectedType (isLiteral : Bool) (parameterIndex : Nat)
    (candidates : List CandidateFacts) : Option PrimitiveKind :=
  if isLiteral then
    match candidates.filter (eligible parameterIndex) with
    | [only] =>
      match only.primitive with
      | some primitive => if contextualNarrows primitive then some primitive else none
      | none => none
    | _ => none
  else none

/-- Facts for the unchecked Array view adaptation, one per guard of the
    original semantic chain: the written value is a contextualizable integer
    literal, the receiver expression is an unsafe cast whose operand carries a
    bound type, that type is the Kotlin Array class whose element type is a
    primitive, and the view itself is a Kotlin Array whose non-nullable
    element type is Any. -/
structure ViewFacts where
  valueIsLiteral : Bool
  receiverIsUnsafeCast : Bool
  castOperandHasType : Bool
  sourceIsKotlinArray : Bool
  sourcePrimitive : Option PrimitiveKind
  viewIsKotlinArray : Bool
  viewElementIsNonNullAny : Bool
  deriving DecidableEq, Repr

/-- The view adaptation fires only when every gate holds and the source
    element primitive belongs to the view narrowing set. -/
def uncheckedViewExpectedType (facts : ViewFacts) : Option PrimitiveKind :=
  if facts.valueIsLiteral && facts.receiverIsUnsafeCast && facts.castOperandHasType &&
      facts.sourceIsKotlinArray && facts.viewIsKotlinArray && facts.viewElementIsNonNullAny then
    match facts.sourcePrimitive with
    | some primitive => if viewNarrows primitive then some primitive else none
    | none => none
  else none

-- Contextual adaptation rules.

theorem contextual_none_without_literal (parameterIndex : Nat) (candidates : List CandidateFacts) :
    contextualExpectedType false parameterIndex candidates = none := rfl

theorem contextual_none_without_unique_eligible (isLiteral : Bool) (parameterIndex : Nat)
    (candidates : List CandidateFacts)
    (count : (candidates.filter (eligible parameterIndex)).length ≠ 1) :
    contextualExpectedType isLiteral parameterIndex candidates = none := by
  simp only [contextualExpectedType]
  split
  · split
    · rename_i only shape
      exfalso
      apply count
      rw [shape]
      rfl
    · rfl
  · rfl

theorem contextual_none_without_primitive (isLiteral : Bool) (parameterIndex : Nat)
    (only : CandidateFacts) (candidates : List CandidateFacts)
    (shape : candidates.filter (eligible parameterIndex) = [only])
    (noPrimitive : only.primitive = none) :
    contextualExpectedType isLiteral parameterIndex candidates = none := by
  simp [contextualExpectedType, shape, noPrimitive]

theorem contextual_accepts_narrowing_literal (parameterIndex : Nat)
    (only : CandidateFacts) (candidates : List CandidateFacts) (primitive : PrimitiveKind)
    (shape : candidates.filter (eligible parameterIndex) = [only])
    (kind : only.primitive = some primitive)
    (narrows : contextualNarrows primitive = true) :
    contextualExpectedType true parameterIndex candidates = some primitive := by
  simp [contextualExpectedType, shape, kind, narrows]

theorem contextual_rejects_non_narrowing_primitive (isLiteral : Bool) (parameterIndex : Nat)
    (only : CandidateFacts) (candidates : List CandidateFacts) (primitive : PrimitiveKind)
    (shape : candidates.filter (eligible parameterIndex) = [only])
    (kind : only.primitive = some primitive)
    (narrows : contextualNarrows primitive = false) :
    contextualExpectedType isLiteral parameterIndex candidates = none := by
  simp [contextualExpectedType, shape, kind, narrows]

/-- Full characterization: the adaptation yields exactly the narrowing
    primitive of a unique eligible candidate's parameter for a literal index. -/
theorem contextual_iff (isLiteral : Bool) (parameterIndex : Nat)
    (candidates : List CandidateFacts) (primitive : PrimitiveKind) :
    contextualExpectedType isLiteral parameterIndex candidates = some primitive ↔
      isLiteral = true ∧ contextualNarrows primitive = true ∧
        ∃ only, candidates.filter (eligible parameterIndex) = [only] ∧ only.primitive = some primitive := by
  constructor
  · intro result
    simp only [contextualExpectedType] at result
    split at result
    · rename_i lit
      split at result
      · rename_i only shape
        split at result
        · rename_i primitive' kind
          split at result
          · rename_i narrows
            simp only [Option.some.injEq] at result
            subst result
            exact ⟨lit, narrows, only, shape, kind⟩
          · contradiction
        · contradiction
      · contradiction
    · contradiction
  · intro hypothesis
    obtain ⟨lit, narrows, only, shape, kind⟩ := hypothesis
    subst lit
    exact contextual_accepts_narrowing_literal parameterIndex only candidates primitive shape kind narrows

theorem contextual_ineligible_candidates_are_irrelevant (isLiteral : Bool) (parameterIndex : Nat)
    (candidates extras : List CandidateFacts)
    (ineligible : ∀ candidate, candidate ∈ extras → eligible parameterIndex candidate = false) :
    contextualExpectedType isLiteral parameterIndex (candidates ++ extras) =
      contextualExpectedType isLiteral parameterIndex candidates := by
  simp only [contextualExpectedType]
  have filtered : (candidates ++ extras).filter (eligible parameterIndex) =
      candidates.filter (eligible parameterIndex) := by
    rw [List.filter_append]
    have empty : extras.filter (eligible parameterIndex) = [] := by
      rw [List.filter_eq_nil_iff]
      intro candidate membership
      simp [ineligible candidate membership]
    rw [empty, List.append_nil]
  rw [filtered]

-- Narrowing-set facts.

theorem contextual_narrowing_set (primitive : PrimitiveKind) :
    contextualNarrows primitive = true ↔
      primitive = .long ∨ primitive = .uint ∨ primitive = .ulong ∨ primitive = .byte ∨ primitive = .short := by
  cases primitive <;> simp [contextualNarrows]

theorem view_narrowing_set (primitive : PrimitiveKind) :
    viewNarrows primitive = true ↔
      primitive = .byte ∨ primitive = .short ∨ primitive = .int ∨ primitive = .long := by
  cases primitive <;> simp [viewNarrows]

/-- The two adaptations deliberately disagree: a bare Int source element
    narrows a literal written through the view, while an Int index parameter
    never steers the index adaptation, and the unsigned index narrowing kinds
    never fire for the view. -/
theorem narrowing_sets_asymmetric :
    viewNarrows .int = true ∧ contextualNarrows .int = false ∧
      contextualNarrows .uint = true ∧ viewNarrows .uint = false ∧
        contextualNarrows .ulong = true ∧ viewNarrows .ulong = false ∧
          contextualNarrows .ubyte = false ∧ viewNarrows .ubyte = false ∧
            contextualNarrows .ushort = false ∧ viewNarrows .ushort = false :=
  ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

-- Unchecked view adaptation rules.

theorem view_none_when_any_gate_fails (facts : ViewFacts)
    (gate : (facts.valueIsLiteral && facts.receiverIsUnsafeCast && facts.castOperandHasType &&
      facts.sourceIsKotlinArray && facts.viewIsKotlinArray && facts.viewElementIsNonNullAny) = false) :
    uncheckedViewExpectedType facts = none := by
  simp [uncheckedViewExpectedType, gate]

theorem and6_true {a b c d e f : Bool}
    (conjunction : (a && b && c && d && e && f) = true) :
    a = true ∧ b = true ∧ c = true ∧ d = true ∧ e = true ∧ f = true := by
  cases a <;> cases b <;> cases c <;> cases d <;> cases e <;> cases f <;> simp_all

theorem view_accepts_narrowing_primitive (facts : ViewFacts) (primitive : PrimitiveKind)
    (gates : facts.valueIsLiteral = true ∧ facts.receiverIsUnsafeCast = true ∧
      facts.castOperandHasType = true ∧ facts.sourceIsKotlinArray = true ∧
        facts.viewIsKotlinArray = true ∧ facts.viewElementIsNonNullAny = true)
    (kind : facts.sourcePrimitive = some primitive)
    (narrows : viewNarrows primitive = true) :
    uncheckedViewExpectedType facts = some primitive := by
  obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ := gates
  simp [uncheckedViewExpectedType, lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows]

theorem view_rejects_non_narrowing_primitive (facts : ViewFacts) (primitive : PrimitiveKind)
    (gates : facts.valueIsLiteral = true ∧ facts.receiverIsUnsafeCast = true ∧
      facts.castOperandHasType = true ∧ facts.sourceIsKotlinArray = true ∧
        facts.viewIsKotlinArray = true ∧ facts.viewElementIsNonNullAny = true)
    (kind : facts.sourcePrimitive = some primitive)
    (narrows : viewNarrows primitive = false) :
    uncheckedViewExpectedType facts = none := by
  obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ := gates
  simp [uncheckedViewExpectedType, lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows]

/-- Full characterization of the view adaptation. -/
theorem view_iff (facts : ViewFacts) (primitive : PrimitiveKind) :
    uncheckedViewExpectedType facts = some primitive ↔
      facts.valueIsLiteral = true ∧ facts.receiverIsUnsafeCast = true ∧
        facts.castOperandHasType = true ∧ facts.sourceIsKotlinArray = true ∧
          facts.viewIsKotlinArray = true ∧ facts.viewElementIsNonNullAny = true ∧
            facts.sourcePrimitive = some primitive ∧ viewNarrows primitive = true := by
  constructor
  · intro result
    simp only [uncheckedViewExpectedType] at result
    split at result
    · rename_i conjunction
      split at result
      · rename_i primitive' kind
        split at result
        · rename_i narrows
          simp only [Option.some.injEq] at result
          subst result
          obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ := and6_true conjunction
          exact ⟨lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows⟩
        · contradiction
      · contradiction
    · contradiction
  · intro hypothesis
    obtain ⟨lit, cast, bound, sourceArray, viewArray, viewAny, kind, narrows⟩ := hypothesis
    exact view_accepts_narrowing_primitive facts primitive
      ⟨lit, cast, bound, sourceArray, viewArray, viewAny⟩ kind narrows

end ParserProofs.IndexedLiteralExpectedType
