import ParserProofs.GCRootFramePlan

namespace ParserProofs.GCRootFramePlan

example : parameterSlot 0 = 0 := rfl
example : parameterSlot 2 = 2 := rfl
example : expressionSlot 3 0 = 3 := rfl
example : expressionSlot 3 2 = 5 := rfl
example : slotCount 3 2 = 5 := rfl

example : parameterSlot 1 < expressionSlot 3 0 := by
  exact parameterSlotPrecedesExpressionSlot (parameterCount := 3)
    (parameterOrdinal := 1) (expressionOrdinal := 0) (by omega)

example : expressionSlot 4 1 < expressionSlot 4 2 := by
  exact expressionSlotsPreserveOrder 4 (by omega)

end ParserProofs.GCRootFramePlan
