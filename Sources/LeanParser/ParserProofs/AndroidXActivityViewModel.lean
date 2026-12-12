set_option warningAsError true

namespace ParserProofs.AndroidXActivityViewModel

/-- Binary owners and descriptors of the AndroidX activity `viewModels` overlay
    ABI. The compiler recognizes the reified inline facade entry on the Kotlin
    file facade, but lowers every call itself to the three constructor shapes
    the real artifact ships: the view-model-store producer, the default-factory
    producer, and `androidx.lifecycle.ViewModelLazy`. -/
def facadeOwner := "androidx/activity/ActivityViewModelLazyKt"
def activityOwner := "androidx/activity/ComponentActivity"
def storeProducerOwner := facadeOwner ++ "$viewModels$1"
def defaultFactoryProducerOwner := facadeOwner ++ "$viewModels$factoryPromise$1"
def lazyModelOwner := "androidx/lifecycle/ViewModelLazy"
def functionOwner := "kotlin/jvm/functions/Function0"
def kClassOwner := "kotlin/reflect/KClass"

def entryName := "viewModels"
def constructorName := "<init>"

def activityType := "L" ++ activityOwner ++ ";"
def functionType := "L" ++ functionOwner ++ ";"
def kClassType := "L" ++ kClassOwner ++ ";"
def lazyType := "Lkotlin/Lazy;"

def entryDescriptor :=
  "(" ++ activityType ++ functionType ++ ")" ++ lazyType

def producerConstructorDescriptor :=
  "(" ++ activityType ++ ")V"

def lazyConstructorDescriptor :=
  "(" ++ kClassType ++ functionType ++ functionType ++ ")V"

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
  | missingStoreConstructor
  | missingDefaultFactoryConstructor
  | missingLazyConstructor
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
  storeProducer : ClassInput
  defaultFactoryProducer : ClassInput
  lazyModel : ClassInput
  deriving Repr

/-- The shape check intentionally excludes staticness. The class reader uses it
    after decoding the access bits, while the classpath predicate combines the
    shape with the row's static bit. -/
def entryShape (owner name descriptor : String) : Bool :=
  owner == facadeOwner && name == entryName && descriptor == entryDescriptor

def staticEntryMethod (owner : String) (method : MethodRow) : Bool :=
  method.isStatic && entryShape owner method.name method.descriptor

def entryPresent (owner : String) (methods : List MethodRow) : Bool :=
  methods.any (staticEntryMethod owner)

/-- Production treats only `protected` as invisible at this lookup point, so a
    package-private constructor row stays eligible; visibility facts are
    reported through observation bits instead. -/
def publicConstructorShape (method : MethodRow) (descriptor : String) : Bool :=
  method.name == constructorName && !method.isProtected && method.descriptor == descriptor

def constructorPresent (methods : List MethodRow) (descriptor : String) : Bool :=
  methods.any fun method => publicConstructorShape method descriptor

theorem entry_present_iff (owner : String) (methods : List MethodRow) :
    entryPresent owner methods = true ↔
      ∃ method ∈ methods, staticEntryMethod owner method = true := by
  simp [entryPresent, List.any_eq_true]

theorem constructor_present_iff (methods : List MethodRow) (descriptor : String) :
    constructorPresent methods descriptor = true ↔
      ∃ method ∈ methods, publicConstructorShape method descriptor = true := by
  simp [constructorPresent, List.any_eq_true]

def exactEntryShape (method : MethodRow) : Bool :=
  method.name == entryName && method.descriptor == entryDescriptor

def instanceEntryShapePresent (methods : List MethodRow) : Bool :=
  methods.any fun method => exactEntryShape method && !method.isStatic

def multipleEligibleEntriesPresent (methods : List MethodRow) : Bool :=
  (methods.filter fun method => exactEntryShape method && method.isStatic).length ≥ 2

def exactConstructorShape (method : MethodRow) (descriptor : String) : Bool :=
  method.name == constructorName && method.descriptor == descriptor

def hostMethods (facts : ClasspathFacts) : List (List MethodRow) :=
  [facts.storeProducer.methods, facts.defaultFactoryProducer.methods, facts.lazyModel.methods]

def hostConstructorDescriptors : List String :=
  [producerConstructorDescriptor, producerConstructorDescriptor, lazyConstructorDescriptor]

def protectedConstructorShapePresent (facts : ClasspathFacts) : Bool :=
  (hostMethods facts).zip hostConstructorDescriptors |>.any fun (methods, descriptor) =>
    methods.any fun method => exactConstructorShape method descriptor && method.isProtected

def packagePrivateConstructorShapePresent (facts : ClasspathFacts) : Bool :=
  (hostMethods facts).zip hostConstructorDescriptors |>.any fun (methods, descriptor) =>
    methods.any fun method => exactConstructorShape method descriptor && method.isPackagePrivate

/-- Diagnostic observations do not change compatibility. They make the reason
    for skipping rows visible to focused tests without adding another
    production-only side channel. -/
def observationBits (facts : ClasspathFacts) : Nat :=
  (if instanceEntryShapePresent facts.facade.methods then 1 else 0) +
  (if protectedConstructorShapePresent facts then 2 else 0) +
  (if multipleEligibleEntriesPresent facts.facade.methods then 4 else 0) +
  (if packagePrivateConstructorShapePresent facts then 8 else 0) +
  (if !facts.storeProducer.present then 16 else 0) +
  (if !facts.defaultFactoryProducer.present then 32 else 0) +
  (if !facts.lazyModel.present then 64 else 0)

def ownerMatches (expected : String) (input : ClassInput) : Bool :=
  input.present && input.owner == expected

def facadeCompatible (input : ClassInput) : Bool :=
  ownerMatches facadeOwner input && input.status == .kotlinFile

structure Selection where
  compatible : Bool
  rejection : Rejection
  observations : Nat
  deriving Repr

def incomplete (rejection : Rejection) (observations : Nat) : Selection :=
  ⟨false, rejection, observations⟩

/-- Gate the overlay in production guard order: facade metadata first, then the
    static exact-descriptor facade entry, then the three public constructor
    shapes on the store producer, the default-factory producer, and
    `ViewModelLazy`. The constructor lookup reads the hierarchy index, so rows
    that classfile exposure filtering would hide still count here exactly like
    production. -/
def selectClasspath (facts : ClasspathFacts) : Selection :=
  let observations := observationBits facts
  if !facadeCompatible facts.facade then
    incomplete .incompleteFacade observations
  else if !entryPresent facadeOwner facts.facade.methods then
    incomplete .missingEntry observations
  else if !constructorPresent facts.storeProducer.methods producerConstructorDescriptor then
    incomplete .missingStoreConstructor observations
  else if !constructorPresent facts.defaultFactoryProducer.methods producerConstructorDescriptor then
    incomplete .missingDefaultFactoryConstructor observations
  else if !constructorPresent facts.lazyModel.methods lazyConstructorDescriptor then
    incomplete .missingLazyConstructor observations
  else
    ⟨true, .none, observations⟩

theorem compatible_fixture_selection_instance :
    (selectClasspath {
      facade := ⟨true, .kotlinFile, facadeOwner, [
        ⟨entryName, entryDescriptor, true, false, false⟩
      ]⟩
      storeProducer := ⟨true, .nonKotlin, storeProducerOwner, [
        ⟨constructorName, producerConstructorDescriptor, false, false, false⟩
      ]⟩
      defaultFactoryProducer := ⟨true, .nonKotlin, defaultFactoryProducerOwner, [
        ⟨constructorName, producerConstructorDescriptor, false, false, false⟩
      ]⟩
      lazyModel := ⟨true, .nonKotlin, lazyModelOwner, [
        ⟨constructorName, lazyConstructorDescriptor, false, false, false⟩
      ]⟩
    }).compatible = true := by
  native_decide

theorem rejection_order_fixture_instances :
    (selectClasspath {
      facade := ⟨true, .kotlinFile, facadeOwner, []⟩
      storeProducer := ⟨false, .missing, storeProducerOwner, []⟩
      defaultFactoryProducer := ⟨false, .missing, defaultFactoryProducerOwner, []⟩
      lazyModel := ⟨false, .missing, lazyModelOwner, []⟩
    }).rejection = .missingEntry ∧
    (selectClasspath {
      facade := ⟨true, .kotlinFile, facadeOwner, [
        ⟨entryName, entryDescriptor, true, false, false⟩
      ]⟩
      storeProducer := ⟨true, .nonKotlin, storeProducerOwner, []⟩
      defaultFactoryProducer := ⟨false, .missing, defaultFactoryProducerOwner, []⟩
      lazyModel := ⟨false, .missing, lazyModelOwner, []⟩
    }).rejection = .missingStoreConstructor ∧
    (selectClasspath {
      facade := ⟨true, .kotlinFile, facadeOwner, [
        ⟨entryName, entryDescriptor, true, false, false⟩
      ]⟩
      storeProducer := ⟨true, .nonKotlin, storeProducerOwner, [
        ⟨constructorName, producerConstructorDescriptor, false, false, false⟩
      ]⟩
      defaultFactoryProducer := ⟨true, .nonKotlin, defaultFactoryProducerOwner, []⟩
      lazyModel := ⟨false, .missing, lazyModelOwner, []⟩
    }).rejection = .missingDefaultFactoryConstructor ∧
    (selectClasspath {
      facade := ⟨true, .kotlinFile, facadeOwner, [
        ⟨entryName, entryDescriptor, true, false, false⟩
      ]⟩
      storeProducer := ⟨true, .nonKotlin, storeProducerOwner, [
        ⟨constructorName, producerConstructorDescriptor, false, false, false⟩
      ]⟩
      defaultFactoryProducer := ⟨true, .nonKotlin, defaultFactoryProducerOwner, [
        ⟨constructorName, producerConstructorDescriptor, false, false, false⟩
      ]⟩
      lazyModel := ⟨true, .nonKotlin, lazyModelOwner, []⟩
    }).rejection = .missingLazyConstructor := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;> native_decide

inductive ReceiverSource where
  | none
  | providedValue
  | expression
  | implicitExtension
  deriving Repr, DecidableEq

inductive CallError where
  | none
  | missingReceiverOrReifiedType
  deriving Repr, DecidableEq

structure CallFacts where
  hasProvidedValue : Bool
  hasReceiverExpression : Bool
  hasImplicitExtension : Bool
  hasReifiedType : Bool
  hasFactoryArgument : Bool
  deriving Repr, DecidableEq

structure CallPlan where
  error : CallError
  receiverSource : ReceiverSource
  copyProvidedFactory : Bool
  nullCheckFactory : Bool
  storeArgumentCount : Nat
  lazyArgumentCount : Nat
  receiverConversionFirst : Bool
  fallbackBeforeToken : Bool
  storeBeforeLazy : Bool
  deriving Repr, DecidableEq

/-- Receiver materialization keeps the production priority: an already
    materialized inline receiver wins over the source receiver expression,
    which wins over an implicit extension receiver. -/
def chooseReceiverSource (hasProvidedValue hasReceiverExpression hasImplicitExtension : Bool) : ReceiverSource :=
  if hasProvidedValue then .providedValue
  else if hasReceiverExpression then .expression
  else if hasImplicitExtension then .implicitExtension
  else .none

/-- The lowering resolves the receiver before the reified type but diagnoses
    both absences with the same production message, so one error covers the
    combined guard. A supplied factory argument is copied first and guarded by
    a null check: a non-null argument skips the fallback producer construction
    at runtime, a null argument falls through to it, and an omitted argument
    constructs the fallback unconditionally. -/
def planCall (facts : CallFacts) : CallPlan :=
  let source := chooseReceiverSource facts.hasProvidedValue facts.hasReceiverExpression facts.hasImplicitExtension
  if source == .none || !facts.hasReifiedType then
    ⟨.missingReceiverOrReifiedType, source, false, false, 0, 0, false, false, false⟩
  else
    ⟨.none, source, facts.hasFactoryArgument, facts.hasFactoryArgument, 1, 3, true, true, true⟩

theorem receiver_source_priority (provided expression implicitExtension : Bool) :
    chooseReceiverSource provided expression implicitExtension =
      (if provided then .providedValue
       else if expression then .expression
       else if implicitExtension then .implicitExtension
       else .none) := by
  cases provided <;> cases expression <;> cases implicitExtension <;> native_decide

theorem error_combines_receiver_and_type_absence_instance :
    planCall ⟨false, false, false, false, false⟩ =
      ⟨.missingReceiverOrReifiedType, .none, false, false, 0, 0, false, false, false⟩ ∧
    planCall ⟨false, true, false, false, false⟩ =
      ⟨.missingReceiverOrReifiedType, .expression, false, false, 0, 0, false, false, false⟩ ∧
    planCall ⟨false, false, false, true, false⟩ =
      ⟨.missingReceiverOrReifiedType, .none, false, false, 0, 0, false, false, false⟩ := by
  refine ⟨?_, ?_, ?_⟩ <;> native_decide

theorem receiver_priority_instances :
    (planCall ⟨true, true, true, true, false⟩).receiverSource = .providedValue ∧
    (planCall ⟨false, true, true, true, false⟩).receiverSource = .expression ∧
    (planCall ⟨false, false, true, true, false⟩).receiverSource = .implicitExtension := by
  refine ⟨?_, ?_, ?_⟩ <;> native_decide

/-- A provided factory argument emits the copy and the null check; an omitted
    argument emits neither, so the default-factory producer construction runs
    unconditionally in the emitted instruction stream. Nullness of a provided
    argument is a runtime value, so the plan cannot distinguish it: the null
    check sequence is what preserves the provided-null fallback semantics. -/
theorem factory_argument_plan_instances :
    planCall ⟨false, true, false, true, true⟩ =
      ⟨.none, .expression, true, true, 1, 3, true, true, true⟩ ∧
    planCall ⟨false, true, false, true, false⟩ =
      ⟨.none, .expression, false, false, 1, 3, true, true, true⟩ := by
  constructor <;> native_decide

end ParserProofs.AndroidXActivityViewModel
