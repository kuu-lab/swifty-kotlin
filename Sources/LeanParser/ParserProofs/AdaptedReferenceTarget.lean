set_option warningAsError true

/- Adapted callable-reference target and capture selection for the JVM
   backend. When a Kotlin callable reference needs argument adaptation
   (defaults, varargs, reordering), the compiler picks one target method in a
   fixed priority order — source methods, then the restricted
   java/util/Map.putIfAbsent collection substitute, then foreign classpath
   imports, then text library methods — and decides which receiver captures
   the adapter closure needs. The proofs pin the priority order, the
   member/extension/inner-constructor capture shapes, and the missing-target
   diagnostic condition. -/

namespace ParserProofs.AdaptedReferenceTarget

/-- Facts about one target-method candidate, extracted on the Swift side from
    the program and import tables. `ownerIsInner` answers whether the class
    owning the method is an inner class; it is only consulted for
    constructors. -/
structure Candidate where
  present : Bool
  isConstructor : Bool
  isStatic : Bool
  ownerIsInner : Bool
  deriving Repr, DecidableEq

/-- The candidate facts seen when no target method is selected: every flag is
    negative, mirroring Swift's optional-chaining defaults on a nil method. -/
def absentCandidate : Candidate := ⟨false, false, false, false⟩

/-- Which target method an adapted reference uses. The collection candidate
    is restricted to java/util/Map.putIfAbsent before it reaches this
    decision; `none` means only a plain function reference (or nothing) is
    available. -/
inductive TargetKind where
  | none
  | source
  | collectionMap
  | foreign
  | text
  deriving Repr, DecidableEq

/-- Semantic facts feeding the target and capture decision. -/
structure Facts where
  source : Candidate
  collection : Candidate
  collectionSupported : Bool
  foreign : Candidate
  text : Candidate
  hasReference : Bool
  extensionInProgram : Bool
  extensionInImports : Bool
  textExtensionReceiver : Bool
  unbound : Bool
  deriving Repr, DecidableEq

/-- Target method selection over plain presence bits, in production priority
    order: source first, then the restricted collection substitute, then
    foreign imports, then text library methods. -/
def selectTargetBits (sourcePresent collectionEligible foreignPresent textPresent : Bool) :
    TargetKind :=
  match sourcePresent with
  | true => .source
  | false =>
    match collectionEligible with
    | true => .collectionMap
    | false =>
      match foreignPresent with
      | true => .foreign
      | false =>
        match textPresent with
        | true => .text
        | false => .none

/-- Target method selection for one facts row. The collection candidate is
    eligible only when it is the supported java/util/Map.putIfAbsent
    substitute. -/
def selectTarget (facts : Facts) : TargetKind :=
  selectTargetBits facts.source.present
    (facts.collection.present && facts.collectionSupported)
    facts.foreign.present facts.text.present

/-- The candidate backing one selected target kind. -/
def candidateFor (facts : Facts) : TargetKind → Candidate
  | .source => facts.source
  | .collectionMap => facts.collection
  | .foreign => facts.foreign
  | .text => facts.text
  | .none => absentCandidate

/-- Constructor classification: the selected method is a present `<init>`. -/
def constructorFlag (present isConstructor : Bool) : Bool :=
  present && isConstructor

/-- Member classification: a present non-static non-constructor method.
    Static imports and constructors never receive a member receiver. -/
def memberFlag (present isStatic constructor : Bool) : Bool :=
  present && !isStatic && !constructor

/-- Inner-constructor classification: constructors of inner classes capture
    the enclosing instance. -/
def innerConstructorFlag (constructor ownerIsInner : Bool) : Bool :=
  constructor && ownerIsInner

/-- An extension member is visible through the program's own extension table,
    the imported classpath extension table, or a text library entry with an
    extension receiver. -/
def extensionMemberOf (facts : Facts) : Bool :=
  facts.extensionInProgram || facts.extensionInImports || facts.textExtensionReceiver

/-- Bound-receiver capture: needed unless the reference is unbound or the
    target shape uses no receiver at all (no member, no extension receiver,
    no enclosing instance). -/
def boundFlag (unbound member extensionMember innerConstructor : Bool) : Bool :=
  !unbound && (member || extensionMember || innerConstructor)

/-- Dispatch-receiver capture: only member extensions carry both a bound
    receiver and a separate dispatch receiver. -/
def dispatchFlag (member extensionMember : Bool) : Bool :=
  member && extensionMember

/-- The full adapted-reference capture plan: the target kind, the derived
    constructor/member/extension/inner-constructor classifications, the two
    capture decisions, and the missing-target diagnostic condition. -/
structure Plan where
  target : TargetKind
  constructor : Bool
  member : Bool
  extensionMember : Bool
  innerConstructor : Bool
  needsBound : Bool
  needsDispatch : Bool
  missingTarget : Bool
  deriving Repr, DecidableEq

/-- The capture plan, mirroring the production decisions. The target is
    missing — and compilation must fail — exactly when no candidate method
    and no plain function reference exists. -/
def plan (facts : Facts) : Plan :=
  let candidate := candidateFor facts (selectTarget facts)
  let constructor := constructorFlag candidate.present candidate.isConstructor
  let member := memberFlag candidate.present candidate.isStatic constructor
  let innerConstructor := innerConstructorFlag constructor candidate.ownerIsInner
  let extensionMember := extensionMemberOf facts
  { target := selectTarget facts
    constructor := constructor
    member := member
    extensionMember := extensionMember
    innerConstructor := innerConstructor
    needsBound := boundFlag facts.unbound member extensionMember innerConstructor
    needsDispatch := dispatchFlag member extensionMember
    missingTarget := (selectTarget facts == TargetKind.none) && !facts.hasReference }

/- Priority-order theorems: each is a definitional reduction over the
   presence bits. -/

theorem source_beats_everything (collectionEligible foreignPresent textPresent : Bool) :
    selectTargetBits true collectionEligible foreignPresent textPresent = .source := rfl

theorem collection_second (foreignPresent textPresent : Bool) :
    selectTargetBits false true foreignPresent textPresent = .collectionMap := rfl

theorem foreign_third (textPresent : Bool) :
    selectTargetBits false false true textPresent = .foreign := rfl

theorem text_last :
    selectTargetBits false false false true = .text := rfl

theorem nothing_selected :
    selectTargetBits false false false false = .none := rfl

theorem source_present_wins (facts : Facts) (h : facts.source.present = true) :
    selectTarget facts = .source := by
  rw [selectTarget, h]
  rfl

theorem unsupported_collection_is_skipped (facts : Facts)
    (hsource : facts.source.present = false)
    (hforeign : facts.foreign.present = true)
    (hsupported : facts.collectionSupported = false) :
    selectTarget facts = .foreign := by
  rw [selectTarget, hsource, hsupported, Bool.and_false, hforeign]
  rfl

/- Capture-shape algebra over plain booleans, proved by finite case
   splitting. -/

theorem member_excludes_constructor (present isStatic isConstructor : Bool)
    (h : memberFlag present isStatic (constructorFlag present isConstructor) = true) :
    constructorFlag present isConstructor = false := by
  cases present <;> cases isStatic <;> cases isConstructor <;> simp_all [memberFlag, constructorFlag]

theorem member_is_never_static (present isStatic constructor : Bool)
    (h : memberFlag present isStatic constructor = true) :
    isStatic = false ∧ present = true := by
  cases present <;> cases isStatic <;> cases constructor <;> simp_all [memberFlag]

theorem dispatch_needs_member_and_extension (member extensionMember : Bool) :
    dispatchFlag member extensionMember = true → member = true ∧ extensionMember = true := by
  cases member <;> cases extensionMember <;> simp_all [dispatchFlag]

theorem unbound_binds_nothing (member extensionMember innerConstructor : Bool) :
    boundFlag true member extensionMember innerConstructor = false := by
  cases member <;> cases extensionMember <;> cases innerConstructor <;> rfl

theorem bound_needs_some_receiver_shape (unbound member extensionMember innerConstructor : Bool)
    (h : boundFlag unbound member extensionMember innerConstructor = true) :
    unbound = false ∧ (member = true ∨ extensionMember = true ∨ innerConstructor = true) := by
  cases unbound <;> cases member <;> cases extensionMember <;> cases innerConstructor <;>
    simp_all [boundFlag]

theorem inner_constructor_is_constructor (constructor ownerIsInner : Bool)
    (h : innerConstructorFlag constructor ownerIsInner = true) :
    constructor = true := by
  cases constructor <;> cases ownerIsInner <;> simp_all [innerConstructorFlag]

theorem missing_target_exact (facts : Facts) :
    (plan facts).missingTarget = true ↔
      selectTarget facts = .none ∧ facts.hasReference = false := by
  cases ht : selectTarget facts <;>
    cases href : facts.hasReference <;>
      simp [plan, ht, href]

/- Production capture shapes, pinned as decidable instances over the full
   facts row. -/

def sourceMemberFacts (unbound : Bool) : Facts :=
  ⟨⟨true, false, false, false⟩, ⟨false, false, false, false⟩, false,
    ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
    false, false, false, false, unbound⟩

/-- A plain source member method captures only the bound receiver. -/
theorem source_member_captures_bound_only :
    (plan (sourceMemberFacts false)).needsBound = true
    ∧ (plan (sourceMemberFacts false)).needsDispatch = false
    ∧ (plan (sourceMemberFacts false)).target = .source := by
  native_decide

/-- An unbound reference to the same member captures nothing. -/
theorem unbound_source_member_captures_nothing :
    (plan (sourceMemberFacts true)).needsBound = false
    ∧ (plan (sourceMemberFacts true)).needsDispatch = false := by
  native_decide

/-- A member extension captures both the bound receiver and the dispatch
    receiver. -/
theorem member_extension_captures_both_receivers :
    let facts : Facts := ⟨⟨true, false, false, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, true, false, false, false⟩
    (plan facts).needsBound = true
    ∧ (plan facts).needsDispatch = true
    ∧ (plan facts).member = true
    ∧ (plan facts).extensionMember = true := by
  native_decide

/-- An inner-class constructor capture applies even though the constructor is
    not a member: the bound receiver is the enclosing instance. -/
theorem inner_constructor_captures_enclosing_instance :
    let facts : Facts := ⟨⟨true, true, false, true⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, false, false, false, false⟩
    (plan facts).innerConstructor = true
    ∧ (plan facts).needsBound = true
    ∧ (plan facts).needsDispatch = false := by
  native_decide

/-- A static or top-level target captures no receiver at all. -/
theorem static_target_captures_nothing :
    let facts : Facts := ⟨⟨true, false, true, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, false, false, false, false⟩
    (plan facts).needsBound = false
    ∧ (plan facts).needsDispatch = false
    ∧ (plan facts).member = false := by
  native_decide

/-- The restricted collection substitute wins over foreign and text
    candidates but loses to source methods. -/
theorem collection_beats_foreign_and_text_only :
    let base : Facts := ⟨⟨false, false, false, false⟩, ⟨true, false, false, false⟩, true,
      ⟨true, false, false, false⟩, ⟨true, false, false, false⟩,
      false, false, false, false, false⟩
    selectTarget base = .collectionMap
    ∧ selectTarget { base with source := ⟨true, false, false, false⟩ } = .source
    ∧ selectTarget { base with collectionSupported := false } = .foreign := by
  native_decide

/-- The missing-target diagnostic fires exactly when no method and no plain
    reference resolves. -/
theorem missing_target_exactly_when_nothing_resolves :
    let empty : Facts := ⟨⟨false, false, false, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨false, false, false, false⟩,
      false, false, false, false, false⟩
    (plan empty).missingTarget = true
    ∧ (plan { empty with hasReference := true }).missingTarget = false
    ∧ (plan { empty with text := ⟨true, false, true, false⟩ }).missingTarget = false := by
  native_decide

/-- A text-library extension member is an extension even when neither the
    program nor the classpath import marks the symbol as an extension. -/
theorem text_extension_receiver_counts_as_extension :
    let facts : Facts := ⟨⟨false, false, false, false⟩, ⟨false, false, false, false⟩, false,
      ⟨false, false, false, false⟩, ⟨true, false, false, false⟩,
      false, false, false, true, false⟩
    (plan facts).extensionMember = true
    ∧ (plan facts).needsBound = true
    ∧ (plan facts).target = .text := by
  native_decide

end ParserProofs.AdaptedReferenceTarget
