set_option warningAsError true

namespace ParserProofs.AndroidXContextService

/-- Binary owners and descriptors of the AndroidX Context service ABI.
    The compiler recognizes the Kotlin file-facade extension, but lowers it to
    the static two-argument `ContextCompat` implementation on the classpath. -/
def facadeOwner := "androidx/core/content/ContextKt"
def compatOwner := "androidx/core/content/ContextCompat"
def contextOwner := "android/content/Context"
def serviceName := "getSystemService"

def contextType := "Landroid/content/Context;"
def classType := "Ljava/lang/Class;"
def objectType := "Ljava/lang/Object;"

def entryDescriptor :=
  "(" ++ contextType ++ ")" ++ objectType

def compatDescriptor :=
  "(" ++ contextType ++ classType ++ ")" ++ objectType

inductive FacadeStatus where
  | missing
  | nonKotlin
  | kotlinNonFile
  | kotlinFile
  deriving Repr, DecidableEq

inductive Rejection where
  | none
  | incompleteFacade
  | missingEntry
  | missingContext
  | missingCompatClass
  | missingCompatMethod
  deriving Repr, DecidableEq

structure MethodRow where
  name : String
  descriptor : String
  isStatic : Bool
  isProtected : Bool
  isPackagePrivate : Bool
  deriving Repr, DecidableEq

structure ClassInput where
  present : Bool
  status : FacadeStatus
  owner : String
  methods : List MethodRow
  deriving Repr

structure ClasspathFacts where
  facade : ClassInput
  contextPresent : Bool
  compat : ClassInput
  deriving Repr

/-- The shape check intentionally excludes staticness. The class reader uses it
    after decoding the access bits, while the classpath predicate combines the
    shape with the row's static bit. -/
def entryShape (owner name descriptor : String) : Bool :=
  owner == facadeOwner && name == serviceName && descriptor == entryDescriptor

def staticEntryMethod (owner : String) (method : MethodRow) : Bool :=
  method.isStatic && entryShape owner method.name method.descriptor

/-- Production treats only `protected` as invisible at this lookup point.
    Package-private rows are normally filtered before indexing; if one reaches
    this model it remains eligible and is reported through observation bits. -/
def accessible (method : MethodRow) : Bool :=
  !method.isProtected

def compatMethod (method : MethodRow) : Bool :=
  method.isStatic && accessible method &&
    method.name == serviceName && method.descriptor == compatDescriptor

def methodAt (methods : List MethodRow) (position : Nat)
    (predicate : MethodRow → Bool) : Bool :=
  match methods[position]? with
  | some method => predicate method
  | none => false

def positions (methods : List MethodRow) : List Nat :=
  List.range methods.length

def entryAt (owner : String) (methods : List MethodRow) (position : Nat) : Bool :=
  methodAt methods position (staticEntryMethod owner)

def compatAt (methods : List MethodRow) (position : Nat) : Bool :=
  methodAt methods position compatMethod

private def fastEntryAt (methods : Array MethodRow) (owner : String) (position : Nat) : Bool :=
  match methods[position]? with
  | some method => staticEntryMethod owner method
  | none => false

private def fastCompatAt (methods : Array MethodRow) (position : Nat) : Bool :=
  match methods[position]? with
  | some method => compatMethod method
  | none => false

def selectEntry (owner : String) (methods : List MethodRow) : Option Nat :=
  let methodArray := methods.toArray
  (positions methods).find? (fastEntryAt methodArray owner)

def selectCompatMethod (methods : List MethodRow) : Option Nat :=
  let methodArray := methods.toArray
  (positions methods).find? (fastCompatAt methodArray)

private theorem fastCompatAt_eq_compatAt (methods : List MethodRow) :
    fastCompatAt methods.toArray = compatAt methods := by
  funext position
  simp [fastCompatAt, compatAt, methodAt, List.getElem?_toArray]

/-- The selected index is the first compatible row in input order. The list
    split comes directly from `List.find?`: every position in `before` was
    examined and rejected before `position` was selected. -/
theorem selectCompatMethod_iff (methods : List MethodRow) (position : Nat) :
    selectCompatMethod methods = some position ↔
      compatAt methods position = true ∧
        ∃ before after, positions methods = before ++ position :: after ∧
          ∀ other ∈ before, compatAt methods other = false := by
  simpa [selectCompatMethod, fastCompatAt_eq_compatAt] using
    (List.find?_eq_some_iff_append (xs := positions methods)
      (p := compatAt methods) (b := position))

theorem selected_compat_method_is_compatible {methods : List MethodRow} {position : Nat}
    (selected : selectCompatMethod methods = some position) :
    compatAt methods position = true :=
  ((selectCompatMethod_iff methods position).mp selected).1

def exactCompatShape (method : MethodRow) : Bool :=
  method.name == serviceName && method.descriptor == compatDescriptor

def wrongStaticnessPresent (methods : List MethodRow) : Bool :=
  methods.any fun method => exactCompatShape method && !method.isStatic

def protectedShapePresent (methods : List MethodRow) : Bool :=
  methods.any fun method => exactCompatShape method && method.isProtected

def packagePrivateShapePresent (methods : List MethodRow) : Bool :=
  methods.any fun method => exactCompatShape method && method.isPackagePrivate

def sameNameOtherDescriptorPresent (methods : List MethodRow) : Bool :=
  methods.any fun method => method.name == serviceName && method.descriptor != compatDescriptor

def multipleEligiblePresent (methods : List MethodRow) : Bool :=
  let methodArray := methods.toArray
  ((positions methods).filter (fastCompatAt methodArray)).length ≥ 2

/-- Diagnostic observations do not change compatibility. They make the reason
    for skipping rows visible to focused tests without adding another
    production-only side channel. -/
def observationBits (methods : List MethodRow) : Nat :=
  (if wrongStaticnessPresent methods then 1 else 0) +
  (if protectedShapePresent methods then 2 else 0) +
  (if packagePrivateShapePresent methods then 4 else 0) +
  (if sameNameOtherDescriptorPresent methods then 8 else 0) +
  (if multipleEligiblePresent methods then 16 else 0)

def ownerMatches (expected : String) (input : ClassInput) : Bool :=
  input.present && input.owner == expected

def facadeCompatible (input : ClassInput) : Bool :=
  ownerMatches facadeOwner input && input.status == .kotlinFile

structure Selection where
  compatible : Bool
  rejection : Rejection
  entryIndex : Option Nat
  methodIndex : Option Nat
  observations : Nat
  deriving Repr

def incomplete (rejection : Rejection) (entryIndex : Option Nat) (observations : Nat) : Selection :=
  ⟨false, rejection, entryIndex, none, observations⟩

/-- Select the injected service entry point in production guard order: facade
    metadata first, then the static facade entry, then the existence of
    `android.content.Context`, and finally the first visible exact-descriptor
    static method in `ContextCompat`. -/
def selectClasspath (facts : ClasspathFacts) : Selection :=
  let observations := observationBits facts.compat.methods
  if !facadeCompatible facts.facade then
    incomplete .incompleteFacade none observations
  else
    match selectEntry facadeOwner facts.facade.methods with
    | none => incomplete .missingEntry none observations
    | some entryIndex =>
      if !facts.contextPresent then
        incomplete .missingContext (some entryIndex) observations
      else if !ownerMatches compatOwner facts.compat then
        incomplete .missingCompatClass (some entryIndex) observations
      else
        match selectCompatMethod facts.compat.methods with
        | none => incomplete .missingCompatMethod (some entryIndex) observations
        | some methodIndex => ⟨true, .none, some entryIndex, some methodIndex, observations⟩

inductive ReceiverSource where
  | none
  | providedValue
  | expression
  | implicitExtension
  deriving Repr, DecidableEq

inductive CallError where
  | none
  | missingReceiver
  | missingReifiedType
  deriving Repr, DecidableEq

structure CallFacts where
  hasProvidedValue : Bool
  hasReceiverExpression : Bool
  hasImplicitExtension : Bool
  hasReifiedType : Bool
  deriving Repr, DecidableEq

structure CallPlan where
  error : CallError
  receiverSource : ReceiverSource
  argumentCount : Nat
  receiverFirst : Bool
  classTokenSecond : Bool
  usesExpressionType : Bool
  deriving Repr, DecidableEq

/-- Receiver materialization keeps the production priority: an already
    materialized inline receiver wins over the source receiver expression,
    which wins over an implicit extension receiver. -/
def chooseReceiverSource (hasProvidedValue hasReceiverExpression hasImplicitExtension : Bool) : ReceiverSource :=
  if hasProvidedValue then .providedValue
  else if hasReceiverExpression then .expression
  else if hasImplicitExtension then .implicitExtension
  else .none

/-- The lowering emits exactly `ContextCompat.getSystemService(receiver, token)`
    and resolves the result from the source expression type. Receiver absence is
    diagnosed before a missing reified type, matching the existing guard order. -/
def planCall (facts : CallFacts) : CallPlan :=
  let source := chooseReceiverSource facts.hasProvidedValue facts.hasReceiverExpression facts.hasImplicitExtension
  if source == .none then
    ⟨.missingReceiver, .none, 0, false, false, false⟩
  else if !facts.hasReifiedType then
    ⟨.missingReifiedType, source, 0, false, false, false⟩
  else
    ⟨.none, source, 2, true, true, true⟩

theorem receiver_source_priority (provided expression implicitExtension : Bool) :
    chooseReceiverSource provided expression implicitExtension =
      (if provided then .providedValue
       else if expression then .expression
       else if implicitExtension then .implicitExtension
       else .none) := by
  cases provided <;> cases expression <;> cases implicitExtension <;> rfl

theorem receiver_error_precedes_type_error (hasReifiedType : Bool) :
    planCall ⟨false, false, false, hasReifiedType⟩ =
      ⟨.missingReceiver, .none, 0, false, false, false⟩ := by
  simp [planCall, chooseReceiverSource]

theorem receiver_priority_with_reified_type (expression implicitExtension : Bool) :
    planCall ⟨true, expression, implicitExtension, true⟩ =
      ⟨.none, .providedValue, 2, true, true, true⟩ ∧
    planCall ⟨false, true, implicitExtension, true⟩ =
      ⟨.none, .expression, 2, true, true, true⟩ ∧
    planCall ⟨false, false, true, true⟩ =
      ⟨.none, .implicitExtension, 2, true, true, true⟩ := by
  simp [planCall, chooseReceiverSource]

theorem missing_reified_type_rejected_when_receiver_present (facts : CallFacts)
    (hRecv : chooseReceiverSource facts.hasProvidedValue facts.hasReceiverExpression facts.hasImplicitExtension ≠ .none)
    (hNoReified : facts.hasReifiedType = false) :
    (planCall facts).error = .missingReifiedType := by
  simp [planCall, hRecv, hNoReified]

theorem compatMethod_iff (method : MethodRow) :
    compatMethod method = true ↔
      method.isStatic = true ∧
      method.isProtected = false ∧
      method.name = serviceName ∧
      method.descriptor = compatDescriptor := by
  simp [compatMethod, accessible, Bool.and_eq_true, beq_iff_eq, and_assoc]

theorem package_private_row_remains_visible_to_selection (method : MethodRow)
    (hStatic : method.isStatic = true)
    (hNotProt : method.isProtected = false)
    (hName : method.name = serviceName)
    (hDesc : method.descriptor = compatDescriptor)
    (hPkgPriv : method.isPackagePrivate = true) :
    selectCompatMethod [method] = some 0 ∧
      packagePrivateShapePresent [method] = true := by
  have hCompat : compatMethod method = true :=
    (compatMethod_iff method).mpr ⟨hStatic, hNotProt, hName, hDesc⟩
  refine ⟨?_, ?_⟩
  · simp [selectCompatMethod, positions, fastCompatAt, hCompat]
  · simp [packagePrivateShapePresent, exactCompatShape, hName, hDesc, hPkgPriv]

theorem classpath_requires_context (facts : ClasspathFacts) (entryIdx : Nat)
    (hFacade : facadeCompatible facts.facade = true)
    (hEntry : selectEntry facadeOwner facts.facade.methods = some entryIdx)
    (hNoContext : facts.contextPresent = false) :
    (selectClasspath facts).compatible = false ∧
      (selectClasspath facts).rejection = .missingContext := by
  simp [selectClasspath, incomplete, hFacade, hEntry, hNoContext]

theorem classpath_compatible_when_all_guards_hold
    (facts : ClasspathFacts) (entryIdx methodIdx : Nat)
    (hFacade : facadeCompatible facts.facade = true)
    (hEntry : selectEntry facadeOwner facts.facade.methods = some entryIdx)
    (hContext : facts.contextPresent = true)
    (hCompatOwner : ownerMatches compatOwner facts.compat = true)
    (hMethod : selectCompatMethod facts.compat.methods = some methodIdx) :
    (selectClasspath facts).compatible = true ∧
      (selectClasspath facts).rejection = .none ∧
      (selectClasspath facts).entryIndex = some entryIdx ∧
      (selectClasspath facts).methodIndex = some methodIdx := by
  simp [selectClasspath, hFacade, hEntry, hContext, hCompatOwner, hMethod]

end ParserProofs.AndroidXContextService
