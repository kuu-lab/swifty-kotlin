set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.InferredPropertyPrecheck

inductive GetterShape where
  | absent
  | expression
  | other
  deriving DecidableEq

inductive SetterShape where
  | absent
  | unit
  | body
  deriving DecidableEq

inductive Probe where
  | skip
  | getter
  | extensionGetter
  | initializer
  | lazyBody
  deriving DecidableEq

structure Shape where
  hasDeclaredType : Bool
  hasBackingField : Bool
  hasReceiver : Bool
  hasResolvedReceiver : Bool
  isVar : Bool
  hasTypeParameters : Bool
  hasContextReceivers : Bool
  getter : GetterShape
  getterHasReturnType : Bool
  setter : SetterShape
  hasInitializer : Bool
  hasDelegate : Bool
  isLazyDelegate : Bool
  hasDelegateParameters : Bool
  hasDelegateExpressionBody : Bool

def canProbeGetter (s : Shape) : Bool :=
  s.getter == .expression && !s.getterHasReturnType && s.setter == .absent && !s.isVar &&
    !s.hasTypeParameters && !s.hasContextReceivers && !s.hasInitializer && !s.hasDelegate

def select (s : Shape) : Probe :=
  if s.hasDeclaredType || s.hasBackingField then
    .skip
  else if s.hasResolvedReceiver then
    if s.hasReceiver && canProbeGetter s then .extensionGetter else .skip
  else if s.hasReceiver then
    .skip
  else if s.getter != .absent then
    if canProbeGetter s then .getter else .skip
  else if s.setter == .body then
    .skip
  else if !s.hasDelegate && s.hasInitializer then
    .initializer
  else if s.hasDelegate && !s.hasInitializer && !s.isVar && !s.hasDelegateParameters &&
      s.isLazyDelegate && s.hasDelegateExpressionBody then
    .lazyBody
  else
    .skip

theorem declaredTypeOrBackingFieldSkips (s : Shape)
    (h : s.hasDeclaredType = true ∨ s.hasBackingField = true) :
    select s = .skip := by
  rcases h with h | h <;> simp [select, h]

theorem unresolvedExtensionSkips (s : Shape)
    (receiver : s.hasReceiver = true) (unresolved : s.hasResolvedReceiver = false) :
    select s = .skip := by
  simp [select, receiver, unresolved]

private theorem iteProbeEq {p : Prop} [Decidable p] (yes no expected : Probe) :
    (if p then yes else no) = expected ↔
      (p ∧ yes = expected) ∨ (¬p ∧ no = expected) := by
  by_cases h : p <;> simp [h]

theorem extensionGetterRequiresResolvedReceiver (s : Shape)
    (h : select s = .extensionGetter) :
    s.hasReceiver = true ∧ s.hasResolvedReceiver = true := by
  simp [select, iteProbeEq, and_assoc] at h
  obtain ⟨_, _, resolved, receiver, _⟩ := h
  exact ⟨receiver, resolved⟩

theorem lazyBodyRequiresLazyDelegate (s : Shape)
    (h : select s = .lazyBody) :
    s.hasDelegate = true ∧ s.isLazyDelegate = true ∧ s.hasDelegateExpressionBody = true := by
  simp [select, iteProbeEq, and_assoc] at h
  obtain ⟨_, _, _, _, _, _, _, hasDelegate, _, _, _, lazyDelegate, body⟩ := h
  exact ⟨hasDelegate, lazyDelegate, body⟩

end ParserProofs.InferredPropertyPrecheck
end

section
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
  (repeat' split) <;> simp_all [and_assoc]
  intros
  simp_all

theorem initializer_iff (s : Shape) :
    select s = .initializer ↔
      s.hasDeclaredType = false ∧ s.hasBackingField = false ∧ s.hasReceiver = false ∧
      s.hasDelegate = false ∧ s.hasInitializer = true ∧
      (s.getterBody ≠ .absentOrUnit ∨ s.setterHasBody = true) := by
  simp only [select]
  (repeat' split) <;> simp_all [and_assoc]
  intros
  simp_all

end ParserProofs.InferredPropertyPublication
end
