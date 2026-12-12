set_option warningAsError true

namespace ParserProofs.GlanceActivityAction

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def glanceFacadeBytes : List UInt8 := asciiBytes "androidx/glance/action/StartActivityActionKt"
def actionNameBytes : List UInt8 := asciiBytes "actionStartActivity"
def defaultNameBytes : List UInt8 := asciiBytes "actionStartActivity$default"
def reifiedDescriptorBytes : List UInt8 :=
  asciiBytes "(Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
def ordinaryDescriptorBytes : List UInt8 :=
  asciiBytes "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;)Landroidx/glance/action/Action;"
def defaultDescriptorBytes : List UInt8 :=
  asciiBytes "(Ljava/lang/Class;Landroidx/glance/action/ActionParameters;ILjava/lang/Object;)Landroidx/glance/action/Action;"

structure MethodFacts where
  owner : List UInt8
  name : List UInt8
  descriptor : List UInt8
  isStatic : Bool
  deriving Repr, DecidableEq

structure DefaultMethodFacts where
  name : List UInt8
  descriptor : List UInt8
  deriving Repr, DecidableEq

def isReifiedMethod (method : MethodFacts) : Bool :=
  method.owner == glanceFacadeBytes &&
    method.isStatic &&
    method.name == actionNameBytes &&
    method.descriptor == reifiedDescriptorBytes

def isOrdinaryMethod (method : MethodFacts) : Bool :=
  method.isStatic &&
    method.name == actionNameBytes &&
    method.descriptor == ordinaryDescriptorBytes

def isDefaultMethod (method : DefaultMethodFacts) : Bool :=
  method.name == defaultNameBytes &&
    method.descriptor == defaultDescriptorBytes

def firstIndexWhere (predicate : α → Bool) : List α → Nat → Option Nat
  | [], _ => none
  | value :: rest, index =>
      if predicate value then some index else firstIndexWhere predicate rest (index + 1)

structure TargetScan where
  reifiedIndex : Option Nat
  ordinaryIndex : Option Nat
  defaultIndex : Option Nat
  deriving Repr, DecidableEq

def scanTarget (ordinary : List MethodFacts) (defaults : List DefaultMethodFacts) : TargetScan :=
  { reifiedIndex := firstIndexWhere isReifiedMethod ordinary 0
    ordinaryIndex := firstIndexWhere isOrdinaryMethod ordinary 0
    defaultIndex := firstIndexWhere isDefaultMethod defaults 0 }

structure TargetSelection where
  reifiedIndex : Nat
  ordinaryIndex : Nat
  defaultIndex : Nat
  deriving Repr, DecidableEq

def completeTarget (scan : TargetScan) : Option TargetSelection :=
  match scan.reifiedIndex, scan.ordinaryIndex, scan.defaultIndex with
  | some reifiedIndex, some ordinaryIndex, some defaultIndex =>
      some { reifiedIndex, ordinaryIndex, defaultIndex }
  | _, _, _ => none

inductive ActivityCallRoute where
  | none
  | ordinary
  | default
  deriving Repr, DecidableEq

inductive ActivityArgumentSlot where
  | activity
  | explicitParameters
  | zeroParameters
  | defaultMask
  | zeroMarker
  deriving Repr, DecidableEq

structure ActivityCallPlan where
  requiresDiagnostic : Bool
  route : ActivityCallRoute
  arguments : List ActivityArgumentSlot
  mask : Nat
  deriving Repr, DecidableEq

def planActivityCall (hasTypeArgument isConcreteClass hasParametersArgument : Bool) : ActivityCallPlan :=
  if !hasTypeArgument || !isConcreteClass then
    { requiresDiagnostic := true, route := .none, arguments := [], mask := 0 }
  else if hasParametersArgument then
    { requiresDiagnostic := false, route := .ordinary,
      arguments := [.activity, .explicitParameters], mask := 0 }
  else
    { requiresDiagnostic := false, route := .default,
      arguments := [.activity, .zeroParameters, .defaultMask, .zeroMarker], mask := 2 }

theorem reified_method_requires_exact_signature (method : MethodFacts)
    (h : isReifiedMethod method = true) :
    method.owner = glanceFacadeBytes ∧ method.isStatic = true ∧
      method.name = actionNameBytes ∧ method.descriptor = reifiedDescriptorBytes := by
  simp [isReifiedMethod] at h
  exact ⟨h.1.1.1, h.1.1.2, h.1.2, h.2⟩

theorem ordinary_method_requires_exact_signature (method : MethodFacts)
    (h : isOrdinaryMethod method = true) :
    method.isStatic = true ∧ method.name = actionNameBytes ∧
      method.descriptor = ordinaryDescriptorBytes := by
  simp [isOrdinaryMethod] at h
  exact ⟨h.1.1, h.1.2, h.2⟩

theorem default_method_requires_exact_signature (method : DefaultMethodFacts)
    (h : isDefaultMethod method = true) :
    method.name = defaultNameBytes ∧ method.descriptor = defaultDescriptorBytes := by
  simp [isDefaultMethod] at h
  exact h

theorem complete_target_requires_every_entry (scan : TargetScan) (selection : TargetSelection)
    (h : completeTarget scan = some selection) :
    scan.reifiedIndex.isSome ∧ scan.ordinaryIndex.isSome ∧ scan.defaultIndex.isSome := by
  cases reified : scan.reifiedIndex <;> cases ordinary : scan.ordinaryIndex <;> cases default : scan.defaultIndex <;>
    simp [completeTarget, reified, ordinary, default] at h ⊢

theorem concrete_activity_is_required (hasTypeArgument isConcreteClass hasParametersArgument : Bool)
    (h : (planActivityCall hasTypeArgument isConcreteClass hasParametersArgument).requiresDiagnostic = false) :
    hasTypeArgument = true ∧ isConcreteClass = true := by
  cases hasTypeArgument <;> cases isConcreteClass <;> cases hasParametersArgument <;>
    simp [planActivityCall] at h ⊢

theorem explicit_parameters_use_the_ordinary_abi :
    planActivityCall true true true =
      { requiresDiagnostic := false, route := .ordinary,
        arguments := [.activity, .explicitParameters], mask := 0 } := rfl

theorem omitted_parameters_use_the_default_abi :
    planActivityCall true true false =
      { requiresDiagnostic := false, route := .default,
        arguments := [.activity, .zeroParameters, .defaultMask, .zeroMarker], mask := 2 } := rfl

theorem target_scan_prefers_the_first_matching_methods :
    scanTarget
      [
        ⟨asciiBytes "other/Owner", actionNameBytes, ordinaryDescriptorBytes, true⟩,
        ⟨glanceFacadeBytes, actionNameBytes, reifiedDescriptorBytes, true⟩,
        ⟨asciiBytes "other/Owner", actionNameBytes, ordinaryDescriptorBytes, true⟩
      ]
      [
        ⟨defaultNameBytes, asciiBytes "()V"⟩,
        ⟨defaultNameBytes, defaultDescriptorBytes⟩
      ] =
      { reifiedIndex := some 1, ordinaryIndex := some 0, defaultIndex := some 1 } := by
  native_decide

theorem missing_reified_method_does_not_complete_the_target :
    completeTarget (scanTarget
      [⟨glanceFacadeBytes, actionNameBytes, ordinaryDescriptorBytes, true⟩]
      [⟨defaultNameBytes, defaultDescriptorBytes⟩]) = none := by
  native_decide

theorem signature_mismatch_does_not_complete_the_target :
    completeTarget (scanTarget
      [
        ⟨glanceFacadeBytes, actionNameBytes, reifiedDescriptorBytes, true⟩,
        ⟨glanceFacadeBytes, actionNameBytes, reifiedDescriptorBytes, true⟩
      ]
      [⟨defaultNameBytes, defaultDescriptorBytes⟩]) = none := by
  native_decide

end ParserProofs.GlanceActivityAction
