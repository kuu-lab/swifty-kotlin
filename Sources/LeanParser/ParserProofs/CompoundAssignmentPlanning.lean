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
