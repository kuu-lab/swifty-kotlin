namespace ParserProofs.PropertyFieldTarget

structure Facts where
  isExtension : Bool
  isDelegated : Bool
  hasAbstractModifier : Bool
  hasAbstractSymbol : Bool
  isInterfaceMember : Bool
  hasExplicitBackingField : Bool
  isMutable : Bool
  getterHasBody : Bool
  setterHasBody : Bool

inductive Plan where
  | reject
  | allow
  | inspectAccessors
  deriving DecidableEq

def excludesField (facts : Facts) : Bool :=
  facts.isExtension || facts.isDelegated || facts.hasAbstractModifier ||
    facts.hasAbstractSymbol || facts.isInterfaceMember

def hasKnownField (facts : Facts) : Bool :=
  facts.hasExplicitBackingField || !facts.getterHasBody ||
    (facts.isMutable && !facts.setterHasBody)

def plan (facts : Facts) : Plan :=
  if excludesField facts then .reject
  else if hasKnownField facts then .allow
  else .inspectAccessors

theorem rejectBeforeStorage (facts : Facts) (excluded : excludesField facts = true) :
    plan facts = .reject := by
  simp [plan, excluded]

theorem allowWithoutInspection (facts : Facts) (included : excludesField facts = false)
    (known : hasKnownField facts = true) : plan facts = .allow := by
  simp [plan, included, known]

theorem inspectOnlyUndecided (facts : Facts) :
    plan facts = .inspectAccessors ↔ excludesField facts = false ∧ hasKnownField facts = false := by
  cases excluded : excludesField facts <;> cases known : hasKnownField facts <;>
    simp [plan, excluded, known]

theorem preservesEligibility (facts : Facts) (getterUsesField setterUsesField : Bool) :
    (match plan facts with
    | .reject => false
    | .allow => true
    | .inspectAccessors => getterUsesField || setterUsesField) =
      (!excludesField facts && (hasKnownField facts || getterUsesField || setterUsesField)) := by
  cases excluded : excludesField facts <;> cases known : hasKnownField facts <;>
    simp [plan, excluded, known]

end ParserProofs.PropertyFieldTarget
