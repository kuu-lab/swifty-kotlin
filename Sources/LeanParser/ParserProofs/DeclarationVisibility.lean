set_option warningAsError true

namespace ParserProofs.DeclarationVisibility

inductive Visibility where
  | publicScope | privateScope | internalScope | protectedScope
  deriving BEq, DecidableEq, Repr

structure Modifiers where
  hasPublic : Bool := false
  hasPrivate : Bool := false
  hasInternal : Bool := false
  hasProtected : Bool := false

def Modifiers.inDiagnosticOrder (modifiers : Modifiers) : List Visibility :=
  [(.privateScope, modifiers.hasPrivate), (.publicScope, modifiers.hasPublic),
    (.internalScope, modifiers.hasInternal), (.protectedScope, modifiers.hasProtected)].filterMap
    fun (visibility, present) => if present then some visibility else none

def declaredVisibility (modifiers : Modifiers) : Visibility :=
  if modifiers.hasPrivate then .privateScope
  else if modifiers.hasInternal then .internalScope
  else if modifiers.hasProtected then .protectedScope
  else .publicScope

def conflicts (modifiers : Modifiers) : List (Visibility × Visibility) :=
  match modifiers.inDiagnosticOrder with
  | first :: second :: rest =>
    -- The first matching pair supplies the diagnostic partner for each modifier.
    (first, second) :: (second, first) :: rest.map (fun visibility => (visibility, first))
  | _ => []

theorem conflicts_report_each_modifier_once (modifiers : Modifiers) :
    let names := (conflicts modifiers).map Prod.fst
    names = (if 2 ≤ modifiers.inDiagnosticOrder.length then modifiers.inDiagnosticOrder else []) ∧
      names.Nodup := by
  cases modifiers with
  | mk pub priv intr prot => cases pub <;> cases priv <;> cases intr <;> cases prot <;> decide

theorem conflict_partners_are_distinct_and_present (modifiers : Modifiers) :
    (conflicts modifiers).all (fun (name, partner) =>
      name != partner && modifiers.inDiagnosticOrder.contains partner) = true := by
  cases modifiers with
  | mk pub priv intr prot => cases pub <;> cases priv <;> cases intr <;> cases prot <;> decide

theorem implicit_visibility_is_public : declaredVisibility {} = .publicScope := rfl

def notMorePermissive (accessor property : Visibility) : Bool :=
  accessor == property || accessor == .privateScope || property == .publicScope

theorem not_more_permissive_refl (visibility : Visibility) :
    notMorePermissive visibility visibility = true := by
  cases visibility <;> decide

theorem not_more_permissive_antisymm (a b : Visibility) :
    notMorePermissive a b = true → notMorePermissive b a = true → a = b := by
  cases a <;> cases b <;> decide

theorem not_more_permissive_trans (a b c : Visibility) :
    notMorePermissive a b = true → notMorePermissive b c = true → notMorePermissive a c = true := by
  cases a <;> cases b <;> cases c <;> decide

theorem internal_and_protected_are_incomparable :
    notMorePermissive .internalScope .protectedScope = false ∧
      notMorePermissive .protectedScope .internalScope = false := by decide

def getterMismatch (property getter : Option Visibility) : Bool :=
  match getter, property with
  | none, _ => false
  | some getter, some property => getter != property
  | some getter, none => getter == .privateScope

def setterMismatch (property setter : Option Visibility) : Bool :=
  match setter, property with
  | some setter, some property => !notMorePermissive setter property
  | _, _ => false

theorem implicit_accessors_are_valid (property : Option Visibility) :
    getterMismatch property none = false ∧ setterMismatch property none = false := by
  cases property <;> simp [getterMismatch, setterMismatch]

theorem explicit_getter_requires_equal_visibility (property getter : Visibility) :
    getterMismatch (some property) (some getter) = false ↔ getter = property := by
  cases property <;> cases getter <;> decide

theorem explicit_setter_cannot_widen_visibility (property setter : Visibility) :
    setterMismatch (some property) (some setter) = false ↔ notMorePermissive setter property = true := by
  cases property <;> cases setter <;> decide

theorem unresolved_override_keeps_legacy_checks (accessor : Visibility) :
    (getterMismatch none (some accessor) = true ↔ accessor = .privateScope) ∧
      setterMismatch none (some accessor) = false := by
  cases accessor <;> decide

end ParserProofs.DeclarationVisibility
