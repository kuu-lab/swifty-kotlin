set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.PropertyModifierTarget

inductive Target where
  | localVariable | delegated | fieldless | backed | inspectGetter
  deriving DecidableEq

structure Input where
  isLocal : Bool
  hasDelegate : Bool
  isAbstract : Bool
  isExpect : Bool
  inInterface : Bool
  isMutable : Bool
  hasInitializer : Bool
  hasExplicitField : Bool
  hasType : Bool
  getterHasBody : Bool
  getterUsesField : Option Bool

structure Result where
  target : Target

def select (i : Input) : Target :=
  if i.isLocal then .localVariable
  else if i.hasDelegate then .delegated
  else if i.isAbstract || i.isExpect || i.inInterface then .fieldless
  else if i.isMutable || i.hasInitializer || i.hasExplicitField || !i.getterHasBody then .backed
  else if !i.hasType then .fieldless
  else match i.getterUsesField with
    | none => .inspectGetter
    | some true => .backed
    | some false => .fieldless

theorem delegatePrecedesStorage (i : Input) (h : i.isLocal = false) (d : i.hasDelegate = true) :
    select i = .delegated := by
  simp [select, h, d]

theorem inspectionTerminates (i : Input) (b : Bool) :
    select { i with getterUsesField := some b } ≠ .inspectGetter := by
  cases b <;> simp [select] <;> grind

-- @describe scalar ParserProofs.Runtime.PropertyModifierTarget.run
def run (input : Input) : Result := ⟨select input⟩

end ParserProofs.Runtime.PropertyModifierTarget
end

section
namespace ParserProofs.Runtime.PropertyStability

inductive Query where
  | memberSymbol
  | topLevel
  | memberDeclaration
  deriving DecidableEq

structure Input where
  query : Query
  facts : UInt16

structure Result where
  stable : Bool

inductive Fact where
  | mutable | openProperty | abstractProperty | imported | extensionProperty
  | nonPackageParent | sourceDeclaration | delegated | customGetter
  | overrideProperty | finalProperty | openOwner | abstractOwner

def Fact.bit : Fact → UInt16
  | .mutable => 0
  | .openProperty => 1
  | .abstractProperty => 2
  | .imported => 3
  | .extensionProperty => 4
  | .nonPackageParent => 5
  | .sourceDeclaration => 6
  | .delegated => 7
  | .customGetter => 8
  | .overrideProperty => 9
  | .finalProperty => 10
  | .openOwner => 11
  | .abstractOwner => 12

def hasFact (facts : UInt16) (fact : Fact) : Bool :=
  (facts &&& (1 <<< fact.bit)) != 0

def memberSymbolEligible (facts : UInt16) : Bool :=
  !(hasFact facts .mutable || hasFact facts .openProperty ||
    hasFact facts .abstractProperty || hasFact facts .imported)

def topLevelEligible (facts : UInt16) : Bool :=
  !(hasFact facts .extensionProperty || hasFact facts .nonPackageParent)

def overrideCanDispatch (facts : UInt16) : Bool :=
  hasFact facts .overrideProperty && !hasFact facts .finalProperty &&
    (hasFact facts .openOwner || hasFact facts .abstractOwner)

def memberDeclarationStable (facts : UInt16) : Bool :=
  hasFact facts .sourceDeclaration && !hasFact facts .extensionProperty &&
    !overrideCanDispatch facts &&
    !(hasFact facts .delegated || hasFact facts .openProperty ||
      hasFact facts .abstractProperty || hasFact facts .customGetter)

theorem explicitFinalPreventsOverrideDispatch {facts : UInt16}
    (isFinal : hasFact facts .finalProperty = true) : overrideCanDispatch facts = false := by
  simp [overrideCanDispatch, isFinal]

theorem stableDeclarationRequiresSource {facts : UInt16}
    (stable : memberDeclarationStable facts = true) : hasFact facts .sourceDeclaration = true := by
  simp only [memberDeclarationStable, Bool.and_eq_true] at stable
  exact stable.1.1.1

-- @describe scalar ParserProofs.Runtime.PropertyStability.run
def run (input : Input) : Result :=
  ⟨match input.query with
    | .memberSymbol => memberSymbolEligible input.facts
    | .topLevel => topLevelEligible input.facts
    | .memberDeclaration => memberDeclarationStable input.facts⟩

end ParserProofs.Runtime.PropertyStability
end
