section

namespace ParserProofs.ContractImplicationPlan

inductive ReturnCondition where
  | normally | returnsTrue | returnsFalse | returnsNull | returnsNotNull
  deriving BEq

inductive Target where
  | valueParameter (index : UInt64)
  | extensionReceiver

inductive Narrowing where
  | nonNull | booleanTrue | booleanFalse | isType
  deriving DecidableEq, Repr

structure Effect where
  condition : ReturnCondition
  target : Target
  narrowing : Narrowing
  hasTargetType : Bool

structure Call where
  result : ReturnCondition
  argumentCount : UInt64
  hasReceiverType : Bool
  hasMemberReceiver : Bool
  parameterMapping : List (UInt64 × UInt64)

structure Operation where
  narrowing : Narrowing
  argumentSlot : UInt64
  effectIndex : Nat
  deriving DecidableEq, Repr

def appliesToReturn (condition result : ReturnCondition) : Bool :=
  condition == .normally || condition == result ||
    (condition == .returnsNotNull && (result == .returnsTrue || result == .returnsFalse))

def argumentSlot (call : Call) : Target → Option UInt64
  | .valueParameter parameter => do
    let (argument, _) ← call.parameterMapping.find? fun (_, mappedParameter) =>
      mappedParameter == parameter
    if argument < call.argumentCount then some argument else none
  | .extensionReceiver =>
    if call.hasReceiverType && call.hasMemberReceiver then some call.argumentCount else none

def operation (call : Call) (effect : Effect) (index : Nat) : Option Operation := do
  if !appliesToReturn effect.condition call.result then none else
    let slot ← argumentSlot call effect.target
    if effect.narrowing == .isType && !effect.hasTargetType then none else
      some ⟨effect.narrowing, slot, index⟩

def plan (call : Call) (effects : List (Effect × Nat)) : List Operation :=
  effects.filterMap fun (effect, index) => operation call effect index

theorem inapplicableEffect (call : Call) (effect : Effect) (index : Nat)
    (h : appliesToReturn effect.condition call.result = false) : operation call effect index = none := by
  simp [operation, h]

theorem planAppend (call : Call) (left right : List (Effect × Nat)) :
    plan call (left ++ right) = plan call left ++ plan call right := by
  simp [plan, List.filterMap_append]

end ParserProofs.ContractImplicationPlan

end

section

namespace ParserProofs.LocalFunctionFlowFacts

inductive Root where
  | mutableLocal (stableReceiver : Bool)
  | immutableLocal (delegated : Bool)
  | property (stableTopLevel : Bool)
  | receiver
  | unsupported

def Root.isStable : Root → Bool
  | .mutableLocal stableReceiver => stableReceiver
  | .immutableLocal delegated => !delegated
  | .property stableTopLevel => stableTopLevel
  | .receiver => true
  | .unsupported => false

def inherits (factStable : Bool) (root : Root) (properties : List Bool) : Bool :=
  factStable && root.isStable && properties.all id

theorem inherits_iff {factStable : Bool} {root : Root} {properties : List Bool} :
    inherits factStable root properties = true ↔
      factStable = true ∧ root.isStable = true ∧ ∀ stable ∈ properties, stable = true := by
  simp [inherits, Bool.and_eq_true, List.all_eq_true, and_assoc]

end ParserProofs.LocalFunctionFlowFacts

end
