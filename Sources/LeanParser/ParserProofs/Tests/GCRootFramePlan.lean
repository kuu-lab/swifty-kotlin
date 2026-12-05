import ParserProofs.GCRootFramePlan

namespace ParserProofs.GCRootFramePlan

example : parameterSlot 0 = 0 := rfl
example : parameterSlot 2 = 2 := rfl
example : expressionSlot 3 0 = 3 := rfl
example : expressionSlot 3 2 = 5 := rfl
example : slotCount 3 2 = 5 := rfl
example : acceptsInstruction 6 1 = true := rfl
example : acceptsInstruction 7 3 = true := rfl
example : acceptsInstruction 10 5 = true := rfl
example : acceptsInstruction 11 0 = false := rfl
example : acceptsInstruction 20 1 = true := rfl

end ParserProofs.GCRootFramePlan
