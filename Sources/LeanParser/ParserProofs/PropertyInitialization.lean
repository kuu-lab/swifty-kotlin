namespace ParserProofs.PropertyInitialization

inductive Owner where
  | file
  | function
  | nominal
  | interface
  | annotationClass
  deriving BEq, Repr, DecidableEq

inductive Accessor where
  | absent
  | bodiless
  | withBody
  deriving BEq, Repr, DecidableEq

inductive Diagnostic where
  | none
  | extensionNeedsAccessors
  | mustInitialize
  | interfaceBackingField
  | mustInitializeOrBeAbstract
  deriving Repr, DecidableEq

inductive Plan where
  | done (diagnostic : Diagnostic)
  | scan (withoutBackingField withBackingField : Diagnostic)
  deriving Repr, DecidableEq

structure Facts where
  isAbstract : Bool := false
  isLateinit : Bool := false
  isExpect : Bool := false
  isExternal : Bool := false
  hasInitializer : Bool := false
  hasDelegate : Bool := false
  hasExplicitBackingField : Bool := false
  owner : Owner := .file
  ownerIsExpect : Bool := false
  allowsImperativeInit : Bool := false
  defersInitialization : Bool := false
  isExtension : Bool := false
  isVar : Bool := false
  getter : Accessor := .absent
  setter : Accessor := .absent
  deriving Repr

def ownerExempts (facts : Facts) : Bool :=
  match facts.owner with
  | .file | .function => false
  | .annotationClass => facts.ownerIsExpect
  | .nominal | .interface =>
    facts.ownerIsExpect ||
      (facts.owner == .interface && facts.getter == .absent && facts.setter == .absent) ||
      facts.allowsImperativeInit || facts.defersInitialization

def missingInitialization (facts : Facts) : Diagnostic :=
  match facts.owner with
  | .interface => .interfaceBackingField
  | .file => .mustInitialize
  | _ =>
    if facts.getter == .withBody || facts.setter == .withBody then .mustInitialize
    else .mustInitializeOrBeAbstract

def plan (facts : Facts) : Plan :=
  if facts.isAbstract || facts.isLateinit || facts.isExpect || facts.isExternal ||
     facts.hasInitializer || facts.hasDelegate || facts.hasExplicitBackingField ||
     ownerExempts facts then
    .done .none
  else if facts.isExtension && (facts.getter == .absent || (facts.isVar && facts.setter == .absent)) then
    .done .extensionNeedsAccessors
  else
    let missing := missingInitialization facts
    let hasRequiredBodies := facts.getter == .withBody && (!facts.isVar || facts.setter == .withBody)
    .scan (if hasRequiredBodies then .none else missing) missing

theorem initializedSkipsScan (facts : Facts) (h : facts.hasInitializer = true) :
    plan facts = .done .none := by
  simp [plan, h]

theorem extensionWithMissingAccessorSkipsScan :
    plan { owner := .nominal, isExtension := true, isVar := true, getter := .withBody } =
      .done .extensionNeedsAccessors := rfl

theorem customInterfaceAccessorsRequireNoBackingField :
    plan { owner := .interface, isVar := true, getter := .withBody, setter := .withBody } =
      .scan .none .interfaceBackingField := rfl

theorem annotationDeferralStillRequiresInitialization :
    plan { owner := .annotationClass, allowsImperativeInit := true, defersInitialization := true } =
      .scan .mustInitializeOrBeAbstract .mustInitializeOrBeAbstract := rfl

end ParserProofs.PropertyInitialization
