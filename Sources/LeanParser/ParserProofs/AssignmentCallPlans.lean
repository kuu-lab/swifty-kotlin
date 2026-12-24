import ParserProofs.CoroutineGC

section

/- Original module: IncrementDecrementCallToDesugaring. -/

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.IncrementDecrementCall

inductive ArgumentGroup where
  | captures | dispatchReceiver | target | context | normalized | reified | defaultMasks
  deriving DecidableEq

inductive Dispatch where
  | runtimeCollection | virtual | direct
  deriving DecidableEq

structure Plan where
  usesDefaultStub : Bool
  virtualUsesDispatchReceiver : Bool
  arguments : List ArgumentGroup
  ordinaryDispatches : List Dispatch

def plan (hasDispatchReceiver hasOmittedDefaults hasExternalCallee hasExternalStub : Bool) : Plan :=
  let usesDefaultStub := hasOmittedDefaults && (!hasExternalCallee || hasExternalStub)
  { usesDefaultStub
    virtualUsesDispatchReceiver := hasDispatchReceiver
    arguments := [.captures] ++ (if hasDispatchReceiver then [.dispatchReceiver] else []) ++
      [.target, .context, .normalized, .reified] ++ (if usesDefaultStub then [.defaultMasks] else [])
    ordinaryDispatches := if usesDefaultStub then [] else [.runtimeCollection, .virtual, .direct] }

theorem target_once (receiver omitted external stub : Bool) :
    ((plan receiver omitted external stub).arguments.filter (· == .target)) = [.target] := by
  cases receiver <;> cases omitted <;> cases external <;> cases stub <;> decide

theorem receiver_precedes_target (omitted external stub : Bool) :
    (plan true omitted external stub).arguments.take 4 =
      [.captures, .dispatchReceiver, .target, .context] := by
  cases omitted <;> cases external <;> cases stub <;> decide

theorem default_stub_excludes_ordinary_dispatch (receiver omitted external stub : Bool) :
    ((plan receiver omitted external stub).usesDefaultStub = true) ↔
      ((plan receiver omitted external stub).ordinaryDispatches = [] ∧
        (plan receiver omitted external stub).arguments.getLast? = some .defaultMasks) := by
  cases receiver <;> cases omitted <;> cases external <;> cases stub <;> decide

theorem external_callee_without_stub (receiver omitted : Bool) :
    (plan receiver omitted true false).ordinaryDispatches = [.runtimeCollection, .virtual, .direct] := by
  cases omitted <;> rfl

end ParserProofs.IncrementDecrementCall
end

section
namespace ParserProofs.IncrementDecrementDesugaring

inductive Target where
  | name | member | indexed
  deriving DecidableEq

inductive EvaluationOrder where
  | saveThenAssign | assignThenSave | assignThenRead
  deriving DecidableEq

inductive Component where
  | name | thisReference | integerLiteral | expression
  deriving DecidableEq

def captureIndexedComponent : Component → Bool
  | .name | .expression => true
  | .thisReference | .integerLiteral => false

structure Plan where
  order : EvaluationOrder
  captures : List Bool

def plan (target : Target) (isPrefix : Bool) (components : List Component) : Plan :=
  let captures := match target with
    | .name => []
    | .member => [true]
    | .indexed => components.map captureIndexedComponent
  let order := match isPrefix, target with
    | false, _ => .saveThenAssign
    | true, .indexed => .assignThenRead
    | true, _ => .assignThenSave
  ⟨order, captures⟩

theorem postfixSavesBeforeAssigning (target : Target) (components : List Component) :
    (plan target false components).order = .saveThenAssign := rfl

theorem prefixNameAndMemberSaveAfterAssignment (components : List Component) :
    (plan .name true components).order = .assignThenSave ∧
    (plan .member true components).order = .assignThenSave := ⟨rfl, rfl⟩

theorem prefixIndexedReadsAfterAssignment (components : List Component) :
    (plan .indexed true components).order = .assignThenRead := rfl

theorem memberAlwaysCapturesReceiver (isPrefix : Bool) (components : List Component) :
    (plan .member isPrefix components).captures = [true] := rfl

theorem indexedCaptureCount (isPrefix : Bool) (components : List Component) :
    (plan .indexed isPrefix components).captures.length = components.length := by
  change (components.map captureIndexedComponent).length = components.length
  simp

theorem indexedCapturesAtOriginalPosition (isPrefix : Bool) (components : List Component) (i : Nat) :
    (plan .indexed isPrefix components).captures[i]? = components[i]?.map captureIndexedComponent := by
  change (components.map captureIndexedComponent)[i]? = components[i]?.map captureIndexedComponent
  simp

theorem indexedCapturesNameReferences (isPrefix : Bool) (rest : List Component) :
    (plan .indexed isPrefix (.name :: rest)).captures = true :: rest.map captureIndexedComponent :=
  rfl

end ParserProofs.IncrementDecrementDesugaring
end

end

section

/- Original module: CompoundAssignmentPlanning. -/

/-! Pure decisions for compound-assignment applicability and target selection. -/

namespace ParserProofs.BuiltinCompoundAssignment

inductive Operation where
  | add | subtract | otherArithmetic | nonArithmetic
  deriving DecidableEq

inductive Operand where
  | other | int | otherNumeric | unsignedNumeric
  | char | nullableChar | string | nullableString | normalizedString | nothing
  deriving DecidableEq

inductive Availability where
  | unavailable | allowed | invalidChar
  deriving DecidableEq

private def involvesChar (lhs rhs : Operand) : Bool :=
  lhs == .char || lhs == .nullableChar || rhs == .char || rhs == .nullableChar

private def isArithmeticOperand : Operand → Bool
  | .int | .otherNumeric | .unsignedNumeric | .char => true
  | _ => false

def invalidCharArithmetic (op : Operation) (lhs rhs : Operand) : Bool :=
  involvesChar lhs rhs &&
    match op with
    | .add =>
      !(lhs == .char && (rhs == .int || rhs == .nothing || rhs == .string))
        && lhs != .string && lhs != .nullableString
    | .subtract => !(lhs == .char && (rhs == .int || rhs == .char))
    | .otherArithmetic => true
    | .nonArithmetic => false

def availability (op : Operation) (lhs rhs : Operand) (rhsApproximated : Bool) : Availability :=
  let charOffset := op == .add || op == .subtract
  if op == .nonArithmetic then .unavailable
  else if (lhs == .char && charOffset && rhs != .int) || invalidCharArithmetic op lhs rhs then
    .invalidChar
  else if op == .add && (lhs == .string || lhs == .nullableString || lhs == .normalizedString) then
    .allowed
  else if lhs == .char then
    if charOffset && rhs == .int then .allowed else .unavailable
  else if rhsApproximated && ((lhs == .unsignedNumeric) != (rhs == .unsignedNumeric)) then
    .unavailable
  else if isArithmeticOperand lhs && isArithmeticOperand rhs then
    .allowed
  else .unavailable

theorem charAssignmentOnlyWithIntOffset (op : Operation) (rhs : Operand) (approximated : Bool) :
    availability op .char rhs approximated = .allowed ↔
      (op = .add ∨ op = .subtract) ∧ rhs = .int := by
  cases op <;> cases rhs <;> cases approximated <;> decide

theorem nullableStringAddition (rhs : Operand) (approximated : Bool) :
    availability .add .nullableString rhs approximated = .allowed := by
  cases rhs <;> rfl

theorem unsignedUpperBoundRequiresUnsignedReceiver (op : Operation) (lhs : Operand)
    (notUnsigned : lhs ≠ .unsignedNumeric)
    (numeric : isArithmeticOperand lhs = true) :
    availability op lhs .unsignedNumeric true ≠ .allowed := by
  cases op <;> cases lhs <;> simp_all [isArithmeticOperand] <;> decide

theorem charDifferenceDoesNotWriteBack (approximated : Bool) :
    invalidCharArithmetic .subtract .char .char = false ∧
    availability .subtract .char .char approximated = .invalidChar := by
  exact ⟨rfl, rfl⟩

end ParserProofs.BuiltinCompoundAssignment

namespace ParserProofs.CompoundAssignmentScope

inductive CandidateKind where
  | other | property | singleton
  deriving DecidableEq

inductive OwnerKind where
  | missing | package | singleton | nominal | other
  deriving DecidableEq

inductive ScopeRole where
  | excluded | shadows | property | singleton
  deriving DecidableEq

def scopeRole (candidate : CandidateKind) (owner : OwnerKind)
    (hasReceiver explicitlyImported : Bool) : ScopeRole :=
  match candidate, owner with
  | .singleton, _ => .singleton
  | .property, .missing | .property, .package => .property
  | .property, .singleton => if hasReceiver || explicitlyImported then .property else .shadows
  | .property, .nominal => if hasReceiver then .property else .excluded
  | _, _ => .excluded

def isObjectProperty (candidate : CandidateKind) (owner : OwnerKind) : Bool :=
  candidate == .property && owner == .singleton

def matchesExplicitImport (wildcard hasAlias aliasMatches pathNameMatches : Bool) : Bool :=
  !wildcard && (if hasAlias then aliasMatches else pathNameMatches)

inductive ReceiverAction where
  | skip | blocked | rememberNullable | select
  deriving DecidableEq

def receiverAction (blocked nullable alreadyRemembered : Bool) : ReceiverAction :=
  if blocked then .blocked
  else if !nullable then .select
  else if alreadyRemembered then .skip
  else .rememberNullable

inductive Target where
  | none | implicitProperty | lexicalProperty | singleton
  deriving DecidableEq

def target (hasImplicit hasProperty hasSingleton : Bool) : Target :=
  if hasImplicit then .implicitProperty
  else if hasProperty then .lexicalProperty
  else if hasSingleton then .singleton
  else .none

inductive MissingDiagnostic where
  | unresolved | dslMarker | backingField
  deriving DecidableEq

def missingDiagnostic (dslBlocked backingField : Bool) : MissingDiagnostic :=
  if dslBlocked then .dslMarker else if backingField then .backingField else .unresolved

theorem other_namespaces_never_shadow (owner hasReceiver explicitlyImported) :
    scopeRole .other owner hasReceiver explicitlyImported = .excluded := by
  cases owner <;> rfl

theorem object_property_shadows_without_implicit_receiver_or_explicit_import :
    scopeRole .property .singleton false false = .shadows := rfl

theorem explicitly_imported_object_property_is_assignable_without_receiver :
    scopeRole .property .singleton false true = .property := rfl

theorem alias_replaces_path_name (aliasMatches pathNameMatches) :
    matchesExplicitImport false true aliasMatches pathNameMatches = aliasMatches := by
  cases aliasMatches <;> rfl

theorem wildcard_never_qualifies (hasAlias aliasMatches pathNameMatches) :
    matchesExplicitImport true hasAlias aliasMatches pathNameMatches = false := rfl

theorem visible_nonnullable_receiver_replaces_nullable_fallback (alreadyRemembered) :
    receiverAction false false alreadyRemembered = .select := rfl

theorem first_nullable_receiver_is_kept :
    receiverAction false true false = .rememberNullable ∧
    receiverAction false true true = .skip := ⟨rfl, rfl⟩

theorem dsl_hidden_receiver_is_never_selected (nullable alreadyRemembered) :
    receiverAction true nullable alreadyRemembered = .blocked := rfl

theorem receiver_beats_lexical_scope (hasProperty hasSingleton) :
    target true hasProperty hasSingleton = .implicitProperty := rfl

theorem lexical_property_beats_singleton (hasSingleton) :
    target false true hasSingleton = .lexicalProperty := rfl

theorem dsl_diagnostic_beats_backing_field_diagnostic (backingField) :
    missingDiagnostic true backingField = .dslMarker := rfl

end ParserProofs.CompoundAssignmentScope

end

section

/- Original module: AssignmentOverloadEligibility. -/

namespace ParserProofs.AssignmentOverloadEligibility

open CoroutineReachability

inductive Gate where
  | reject | eligible | needsGraph
  deriving DecidableEq

def checkProperty (markedProperties : Array UInt64) (targetProperty : UInt64)
    (hasMarkedTypes : Bool) : Gate :=
  if targetProperty ∈ markedProperties then .eligible
  else if hasMarkedTypes then .needsGraph
  else .reject

theorem markedProperty (markedProperties : Array UInt64) (targetProperty : UInt64)
    (hasMarkedTypes : Bool) (marked : targetProperty ∈ markedProperties) :
    checkProperty markedProperties targetProperty hasMarkedTypes = .eligible := by
  simp [checkProperty, marked]

theorem noMarks (targetProperty : UInt64) : checkProperty #[] targetProperty false = .reject := by
  simp [checkProperty]

theorem requiresGraph (markedProperties : Array UInt64) (targetProperty : UInt64)
    (unmarked : targetProperty ∉ markedProperties) :
    checkProperty markedProperties targetProperty true = .needsGraph := by
  simp [checkProperty, unmarked]

/-- Node 0 links to the nominal roots. Edges from registered types lead to
    the synthetic sink at node 1. -/
def hasReachableMark (graph : Graph) : Bool :=
  1 ∈ blockOrder graph

theorem markedTypeReachable (graph : Graph) : hasReachableMark graph = true ↔ Reachable graph 1 := by
  simp [hasReachableMark, mem_blockOrder]

end ParserProofs.AssignmentOverloadEligibility

end
