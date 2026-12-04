set_option warningAsError true

namespace ParserProofs.GCRootFramePlan

inductive PrimitiveNullability where
  | nonNull | nullable | platformType

inductive RootType where
  | unknown | error | unit | nullableUnit | platformUnit | nothing | any | stringStruct
  | primitive (nullability : PrimitiveNullability)
  | classType | typeParam | functionType | intersection | kClassType

inductive SymbolKind where
  | unknown | object | property | field | backingField | other

def isReferenceType : RootType → Bool
  | .unknown | .any | .classType | .typeParam | .functionType | .intersection | .kClassType => true
  | .primitive .nullable | .primitive .platformType => true
  | .error | .unit | .nullableUnit | .platformUnit | .nothing | .stringStruct | .primitive .nonNull => false

def isDeclaredGlobalRoot (isThreadLocal : Bool) (type : RootType) : Bool :=
  !isThreadLocal && isReferenceType type

def isUndeclaredGlobalRoot (isThreadLocal : Bool) (kind : SymbolKind) : Bool :=
  !isThreadLocal && (match kind with
    | .object | .property | .field | .backingField => isReferenceType .unknown
    | .unknown | .other => false)

theorem threadLocalGlobalsAreExcluded (type : RootType) (kind : SymbolKind) :
    isDeclaredGlobalRoot true type = false ∧ isUndeclaredGlobalRoot true kind = false := by
  exact ⟨rfl, rfl⟩

theorem declaredStaticGlobalUsesReferenceType (type : RootType) :
    isDeclaredGlobalRoot false type = isReferenceType type := by
  rfl

def parameterSlot (ordinal : Nat) : Nat :=
  ordinal

def expressionSlot (parameterCount ordinal : Nat) : Nat :=
  parameterCount + ordinal

def slotCount (parameterCount expressionCount : Nat) : Nat :=
  parameterCount + expressionCount

theorem parameterSlotInjective {left right : Nat}
    (same : parameterSlot left = parameterSlot right) : left = right := by
  simpa [parameterSlot] using same

theorem expressionSlotInjective {parameterCount left right : Nat}
    (same : expressionSlot parameterCount left = expressionSlot parameterCount right) :
    left = right := by
  unfold expressionSlot at same
  omega

theorem parameterSlotsPreserveOrder {left right : Nat}
    (before : left < right) : parameterSlot left < parameterSlot right := by
  simpa [parameterSlot] using before

theorem expressionSlotsPreserveOrder (parameterCount : Nat) {left right : Nat}
    (before : left < right) :
    expressionSlot parameterCount left < expressionSlot parameterCount right := by
  unfold expressionSlot
  omega

theorem parameterSlotPrecedesExpressionSlot {parameterCount parameterOrdinal expressionOrdinal : Nat}
    (isParameter : parameterOrdinal < parameterCount) :
    parameterSlot parameterOrdinal < expressionSlot parameterCount expressionOrdinal := by
  unfold parameterSlot expressionSlot
  omega

theorem parameterAndExpressionSlotsDisjoint {parameterCount parameterOrdinal expressionOrdinal : Nat}
    (isParameter : parameterOrdinal < parameterCount) :
    parameterSlot parameterOrdinal ≠ expressionSlot parameterCount expressionOrdinal := by
  have before := parameterSlotPrecedesExpressionSlot (parameterCount := parameterCount)
    (parameterOrdinal := parameterOrdinal) (expressionOrdinal := expressionOrdinal) isParameter
  omega

theorem slotCoverage {slot parameterCount expressionCount : Nat}
    (inside : slot < slotCount parameterCount expressionCount) :
    (slot < parameterCount ∧ parameterSlot slot = slot) ∨
      (slot - parameterCount < expressionCount ∧
        expressionSlot parameterCount (slot - parameterCount) = slot) := by
  unfold slotCount at inside
  unfold parameterSlot expressionSlot
  by_cases isParameter : slot < parameterCount
  · exact Or.inl ⟨isParameter, rfl⟩
  · right
    omega

end ParserProofs.GCRootFramePlan
