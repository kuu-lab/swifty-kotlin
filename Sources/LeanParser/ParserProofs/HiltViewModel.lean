set_option warningAsError true

namespace ParserProofs.HiltViewModel

/-- Binary owners and descriptors of the AndroidX Hilt navigation-compose ABI.
    The keyed shape is the post-1.1 public shape. It is classified so an
    incomplete or newer facade is rejected explicitly instead of being treated
    as the legacy owner-only ABI. -/
def hiltFacadeOwner := "androidx/hilt/navigation/compose/HiltViewModelKt"
def viewModelFacadeOwner := "androidx/lifecycle/viewmodel/compose/ViewModelKt"
def localOwnerOwner := "androidx/lifecycle/viewmodel/compose/LocalViewModelStoreOwner"

def hiltViewModelName := "hiltViewModel"
def createFactoryName := "createHiltViewModelFactory"
def getCurrentName := "getCurrent"
def viewModelName := "viewModel"

def storeOwnerType := "Landroidx/lifecycle/ViewModelStoreOwner;"
def composerType := "Landroidx/compose/runtime/Composer;"
def factoryType := "Landroidx/lifecycle/ViewModelProvider$Factory;"
def modelType := "Landroidx/lifecycle/ViewModel;"
def extrasType := "Landroidx/lifecycle/viewmodel/CreationExtras;"
def stringType := "Ljava/lang/String;"
def classType := "Ljava/lang/Class;"

def legacyReifiedDescriptor :=
  "(" ++ storeOwnerType ++ composerType ++ "II)" ++ modelType

def keyedReifiedDescriptor :=
  "(" ++ storeOwnerType ++ stringType ++ composerType ++ "II)" ++ modelType

def localOwnerDescriptor :=
  "(" ++ composerType ++ "I)" ++ storeOwnerType

def factoryDescriptor :=
  "(" ++ storeOwnerType ++ composerType ++ "I)" ++ factoryType

def viewModelDescriptor :=
  "(" ++ classType ++ storeOwnerType ++ stringType ++ factoryType ++ extrasType ++ composerType ++ "II)" ++ modelType

inductive Version where
  | none
  | legacy
  | keyed
  deriving Repr, DecidableEq

inductive FacadeStatus where
  | missing
  | nonKotlin
  | kotlinNonFile
  | kotlinFile
  deriving Repr, DecidableEq

inductive Rejection where
  | none
  | noComposeRuntime
  | incompleteFacade
  | reifiedWrongStaticness
  | reifiedInaccessible
  | unsupportedKeyedVersion
  | missingReified
  | missingOwnerAccessor
  | missingFactory
  | missingViewModel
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
  hasComposeRuntime : Bool
  hiltFacade : ClassInput
  localOwner : ClassInput
  viewModelFacade : ClassInput
  deriving Repr

/-- The visibility predicate mirrors the production classpath lookup: rows
    have already gone through classfile inclusion filtering, and the feature
    lookup itself rejects only protected members. Package-private rows are
    retained as an observation bit so malformed fixtures remain visible in
    diagnostics. -/
def accessible (method : MethodRow) : Bool :=
  !method.isProtected

def compatibleMethod (name descriptor : String) (static : Bool) (method : MethodRow) : Bool :=
  method.name == name &&
  method.descriptor == descriptor &&
  method.isStatic == static &&
  accessible method

def firstMatch (methods : List MethodRow) (name descriptor : String) (static : Bool) : Option Nat :=
  match methods with
  | [] => none
  | method :: rest =>
    if compatibleMethod name descriptor static method then
      some 0
    else
      (firstMatch rest name descriptor static).map (· + 1)

def anyMethod (methods : List MethodRow) (predicate : MethodRow → Bool) : Bool :=
  methods.any predicate

def exactReifiedShape (method : MethodRow) : Bool :=
  method.name == hiltViewModelName && method.descriptor == legacyReifiedDescriptor

def keyedReifiedShape (method : MethodRow) : Bool :=
  method.name == hiltViewModelName && method.descriptor == keyedReifiedDescriptor

def reifiedWrongStaticness (methods : List MethodRow) : Bool :=
  anyMethod methods fun method => exactReifiedShape method && method.isStatic != true

def reifiedInaccessible (methods : List MethodRow) : Bool :=
  anyMethod methods fun method => exactReifiedShape method && !accessible method

def keyedReifiedPresent (methods : List MethodRow) : Bool :=
  anyMethod methods keyedReifiedShape

def otherReifiedDescriptorPresent (methods : List MethodRow) : Bool :=
  anyMethod methods fun method =>
    method.name == hiltViewModelName &&
    method.descriptor != legacyReifiedDescriptor &&
    method.descriptor != keyedReifiedDescriptor

def packagePrivateCompatibleShapePresent (methods : List MethodRow) : Bool :=
  anyMethod methods fun method => exactReifiedShape method && method.isPackagePrivate

def observationBits (methods : List MethodRow) : Nat :=
  (if reifiedWrongStaticness methods then 1 else 0) +
  (if reifiedInaccessible methods then 2 else 0) +
  (if keyedReifiedPresent methods then 4 else 0) +
  (if otherReifiedDescriptorPresent methods then 8 else 0) +
  (if packagePrivateCompatibleShapePresent methods then 16 else 0)

def ownerMatches (expected : String) (input : ClassInput) : Bool :=
  input.present && input.owner == expected

structure Selection where
  compatible : Bool
  version : Version
  rejection : Rejection
  reifiedIndex : Option Nat
  ownerIndex : Option Nat
  factoryIndex : Option Nat
  modelIndex : Option Nat
  observations : Nat
  deriving Repr

def incomplete (rejection : Rejection) (observations : Nat) : Selection :=
  ⟨false, .none, rejection, none, none, none, none, observations⟩

def selectReified (methods : List MethodRow) : Option Nat × Version × Rejection :=
  match firstMatch methods hiltViewModelName legacyReifiedDescriptor true with
  | some index => (some index, .legacy, .none)
  | none =>
    if reifiedWrongStaticness methods then (none, .none, .reifiedWrongStaticness)
    else if reifiedInaccessible methods then (none, .none, .reifiedInaccessible)
    else if keyedReifiedPresent methods then (none, .keyed, .unsupportedKeyedVersion)
    else (none, .none, .missingReified)

/-- Select the four classpath entry points in the same order as production.
    A facade missing Kotlin file-facade metadata, a wrong owner, a wrong
    descriptor, an inaccessible row, or a static/instance mismatch is not a
    compatible ABI. -/
def selectClasspath (facts : ClasspathFacts) : Selection :=
  let observations := observationBits facts.hiltFacade.methods
  if !facts.hasComposeRuntime then
    incomplete .noComposeRuntime observations
  else if facts.hiltFacade.status != .kotlinFile || !ownerMatches hiltFacadeOwner facts.hiltFacade then
    incomplete .incompleteFacade observations
  else
    let (reified, version, reifiedRejection) := selectReified facts.hiltFacade.methods
    match reified with
    | none => ⟨false, version, reifiedRejection, none, none, none, none, observations⟩
    | some reifiedIndex =>
      match firstMatch facts.localOwner.methods getCurrentName localOwnerDescriptor false with
      | none => ⟨false, version, .missingOwnerAccessor, some reifiedIndex, none, none, none, observations⟩
      | some ownerIndex =>
        if !ownerMatches localOwnerOwner facts.localOwner then
          ⟨false, version, .missingOwnerAccessor, some reifiedIndex, none, none, none, observations⟩
        else
          match firstMatch facts.hiltFacade.methods createFactoryName factoryDescriptor true with
          | none => ⟨false, version, .missingFactory, some reifiedIndex, some ownerIndex, none, none, observations⟩
          | some factoryIndex =>
            match firstMatch facts.viewModelFacade.methods viewModelName viewModelDescriptor true with
            | none => ⟨false, version, .missingViewModel, some reifiedIndex, some ownerIndex, some factoryIndex, none, observations⟩
            | some modelIndex =>
              if !ownerMatches viewModelFacadeOwner facts.viewModelFacade then
                ⟨false, version, .missingViewModel, some reifiedIndex, some ownerIndex, some factoryIndex, none, observations⟩
              else
                ⟨true, version, .none, some reifiedIndex, some ownerIndex, some factoryIndex, some modelIndex, observations⟩

def classifyReified (owner name descriptor : String) : Version :=
  if owner == hiltFacadeOwner && name == hiltViewModelName && descriptor == legacyReifiedDescriptor then
    .legacy
  else if owner == hiltFacadeOwner && name == hiltViewModelName && descriptor == keyedReifiedDescriptor then
    .keyed
  else
    .none

theorem classify_reified_has_one_version (owner name descriptor : String) :
    classifyReified owner name descriptor = .legacy →
    classifyReified owner name descriptor ≠ .keyed := by
  intro legacy keyed
  rw [legacy] at keyed
  contradiction

inductive OwnerSource where
  | none
  | explicit
  | local
  deriving Repr, DecidableEq

inductive CallError where
  | none
  | missingComposerOrType
  | invalidDefaultMask
  deriving Repr, DecidableEq

structure CallFacts where
  hasExplicitOwner : Bool
  hasComposer : Bool
  hasReifiedType : Bool
  parameterCount : Nat
  defaultIndex : Nat
  maskBitWidth : Nat
  deriving Repr, DecidableEq

structure CallPlan where
  error : CallError
  ownerSource : OwnerSource
  useLocalNullCheck : Bool
  keyIsNull : Bool
  extrasAreNull : Bool
  defaultMask : Nat
  defaultMaskWord : Nat
  deriving Repr, DecidableEq

/-- The Hilt lowering emits exactly one JVM Int default-mask word. It is
    valid only when the defaulted parameter exists and the whole logical
    parameter list fits in that mask word. -/
def defaultMaskPlan (parameterCount defaultIndex maskBitWidth : Nat) : Option Nat :=
  if defaultIndex < parameterCount && parameterCount ≤ maskBitWidth && maskBitWidth ≤ 32 && maskBitWidth ≠ 0 then
    some (2 ^ defaultIndex)
  else
    none

def planCall (facts : CallFacts) : CallPlan :=
  if !facts.hasComposer || !facts.hasReifiedType then
    ⟨.missingComposerOrType, .none, false, false, false, 0, 0⟩
  else
    match defaultMaskPlan facts.parameterCount facts.defaultIndex facts.maskBitWidth with
    | none => ⟨.invalidDefaultMask, .none, false, false, false, 0, 0⟩
    | some mask =>
      if facts.hasExplicitOwner then
        ⟨.none, .explicit, false, true, true, mask, facts.defaultIndex / facts.maskBitWidth⟩
      else
        ⟨.none, .local, true, true, true, mask, facts.defaultIndex / facts.maskBitWidth⟩

theorem default_mask_plan_boundary (parameterCount defaultIndex maskBitWidth mask : Nat)
    (h : defaultMaskPlan parameterCount defaultIndex maskBitWidth = some mask) :
    defaultIndex < parameterCount ∧
      parameterCount ≤ maskBitWidth ∧
      maskBitWidth ≤ 32 ∧
      mask = 2 ^ defaultIndex := by
  unfold defaultMaskPlan at h
  split at h
  · rename_i valid
    simp at valid
    injection h with maskEq
    refine ⟨?_, ?_, ?_, maskEq.symm⟩ <;> omega
  · contradiction

theorem default_mask_stays_in_first_word (parameterCount defaultIndex maskBitWidth mask : Nat)
    (h : defaultMaskPlan parameterCount defaultIndex maskBitWidth = some mask) :
    defaultIndex / maskBitWidth = 0 := by
  have boundary := default_mask_plan_boundary parameterCount defaultIndex maskBitWidth mask h
  have index_lt_width : defaultIndex < maskBitWidth := by omega
  exact Nat.div_eq_of_lt index_lt_width

theorem explicit_owner_plan_instance :
    planCall ⟨true, true, true, 5, 4, 32⟩ =
      ⟨.none, .explicit, false, true, true, 16, 0⟩ := by
  native_decide

theorem local_owner_plan_instance :
    planCall ⟨false, true, true, 5, 4, 32⟩ =
      ⟨.none, .local, true, true, true, 16, 0⟩ := by
  native_decide

theorem mask_boundary_instances :
    planCall ⟨false, true, true, 32, 31, 32⟩ =
      ⟨.none, .local, true, true, true, 2147483648, 0⟩ ∧
    planCall ⟨false, true, true, 5, 5, 32⟩ =
      ⟨.invalidDefaultMask, .none, false, false, false, 0, 0⟩ ∧
    planCall ⟨false, true, true, 33, 4, 32⟩ =
      ⟨.invalidDefaultMask, .none, false, false, false, 0, 0⟩ := by
  constructor
  · native_decide
  · constructor <;> native_decide

theorem compatible_fixture_selection_instance :
    (selectClasspath {
      hasComposeRuntime := true
      hiltFacade := ⟨true, .kotlinFile, hiltFacadeOwner, [
        ⟨hiltViewModelName, legacyReifiedDescriptor, true, false, false⟩,
        ⟨createFactoryName, factoryDescriptor, true, false, false⟩
      ]⟩
      localOwner := ⟨true, .nonKotlin, localOwnerOwner, [
        ⟨getCurrentName, localOwnerDescriptor, false, false, false⟩
      ]⟩
      viewModelFacade := ⟨true, .nonKotlin, viewModelFacadeOwner, [
        ⟨viewModelName, viewModelDescriptor, true, false, false⟩
      ]⟩
    }).compatible = true := by
  native_decide

theorem keyed_fixture_is_rejected_instance :
    (selectClasspath {
      hasComposeRuntime := true
      hiltFacade := ⟨true, .kotlinFile, hiltFacadeOwner, [
        ⟨hiltViewModelName, keyedReifiedDescriptor, true, false, false⟩,
        ⟨createFactoryName, factoryDescriptor, true, false, false⟩
      ]⟩
      localOwner := ⟨true, .nonKotlin, localOwnerOwner, [
        ⟨getCurrentName, localOwnerDescriptor, false, false, false⟩
      ]⟩
      viewModelFacade := ⟨true, .nonKotlin, viewModelFacadeOwner, [
        ⟨viewModelName, viewModelDescriptor, true, false, false⟩
      ]⟩
    }).rejection = .unsupportedKeyedVersion := by
  native_decide

end ParserProofs.HiltViewModel
