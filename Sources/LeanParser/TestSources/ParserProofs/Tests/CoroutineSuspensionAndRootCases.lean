import ParserProofs.CoroutineGC

section
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.GCFrameExitPlan

example : frameExitEvents = [.frameExit, .returnValue] := rfl
example : (plan true false false).events = [.frameExit, .returnValue] := rfl
example : (plan false true true).events = [.frameExit, .returnValue] := rfl
example : (plan true false false).rootFrameExitCount = 1 := rfl
example : (plan false false false).rootFrameExitCount = 0 := rfl

end ParserProofs.GCFrameExitPlan
end

section
namespace ParserProofs.GCRootClearance

example : clearancePlan [0, 1, 2] #[false, true, false] #[0, 1, 2] 3 = [0, 2] := by decide
example : clearancePlan [0, 1] #[false, false] #[0, 1] 2 = [0, 1] := by decide
example : clearancePlan [0, 1] #[false, false] #[0, 2] 2 = [0] := by decide
example : clearancePlan [1] #[false, false] #[0] 2 = [] := by decide

end ParserProofs.GCRootClearance
end

section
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
end

end

section
namespace ParserProofs.Tests.SuspensionContexts

open ParserProofs.SuspensionContexts

private def inlinePlain : LambdaFacts := { suppliesSuspension := false, inheritsInline := true }
private def nonInlinePlain : LambdaFacts := { suppliesSuspension := false, inheritsInline := false }
private def suspendInline : LambdaFacts := { suppliesSuspension := true, inheritsInline := true }
private def suspendNonInline : LambdaFacts := { suppliesSuspension := true, inheritsInline := false }

example : allowsSuspension true [] = true := by decide
example : allowsSuspension false [] = false := by decide
example : allowsSuspension true [inlinePlain] = true := by decide
example : allowsSuspension false [inlinePlain] = false := by decide
example : allowsSuspension true [nonInlinePlain] = false := by decide
example : allowsSuspension false [nonInlinePlain, suspendInline] = true := by decide
example : allowsSuspension true [suspendNonInline, nonInlinePlain] = false := by decide
example : allowsSuspension false [nonInlinePlain, inlinePlain, suspendNonInline, inlinePlain] = true := by decide
example : allowsSuspension true [suspendInline, inlinePlain, nonInlinePlain, inlinePlain] = false := by decide

end ParserProofs.Tests.SuspensionContexts

end
