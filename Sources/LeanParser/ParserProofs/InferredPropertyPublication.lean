set_option warningAsError true

namespace ParserProofs.InferredPropertyPublication

inductive AccessorBody where
  | absentOrUnit
  | block
  | expression
  deriving DecidableEq

inductive Publication where
  | ineligible
  | getter
  | initializer
  deriving DecidableEq

structure Shape where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasDelegate : Bool
  hasInitializer : Bool
  isVar : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  getterHasReturnType : Bool
  getterBody : AccessorBody
  hasSetter : Bool
  setterHasBody : Bool

def select (s : Shape) : Publication :=
  if s.hasDeclaredType || s.hasBackingField || s.hasReceiver || s.hasDelegate then
    .ineligible
  else if s.hasInitializer then
    if s.getterBody != .absentOrUnit || s.setterHasBody then .initializer else .ineligible
  else if !s.isVar && !s.hasContextReceivers && !s.hasTypeParameters && !s.hasSetter &&
      !s.getterHasReturnType && s.getterBody == .expression then
    .getter
  else
    .ineligible

theorem getter_iff (s : Shape) :
    select s = .getter ↔
      s.hasDeclaredType = false ∧ s.hasBackingField = false ∧ s.hasReceiver = false ∧
      s.hasDelegate = false ∧ s.hasInitializer = false ∧ s.isVar = false ∧
      s.hasContextReceivers = false ∧ s.hasTypeParameters = false ∧ s.hasSetter = false ∧
      s.getterHasReturnType = false ∧ s.getterBody = .expression := by
  simp only [select]
  (repeat' split) <;> simp_all [Bool.or_eq_false_iff, and_assoc]
  intros
  simp_all

theorem initializer_iff (s : Shape) :
    select s = .initializer ↔
      s.hasDeclaredType = false ∧ s.hasBackingField = false ∧ s.hasReceiver = false ∧
      s.hasDelegate = false ∧ s.hasInitializer = true ∧
      (s.getterBody ≠ .absentOrUnit ∨ s.setterHasBody = true) := by
  simp only [select]
  (repeat' split) <;> simp_all [Bool.or_eq_false_iff, and_assoc]
  intros
  simp_all

end ParserProofs.InferredPropertyPublication
