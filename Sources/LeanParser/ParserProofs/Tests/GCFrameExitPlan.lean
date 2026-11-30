import ParserProofs.GCFrameExitPlan

namespace ParserProofs.GCFrameExitPlan

example : frameExitEvents true = [.frameLeave, .shadowPop, .stackTraceExit, .returnValue] := rfl
example : frameExitEvents false = [.shadowPop, .stackTraceExit, .returnValue] := rfl
example : (plan true true false).rootFrameExitCount = 1 := rfl
example : (plan false true false).rootFrameExitCount = 0 := rfl
example : (plan true false true).handoffPendingRoot = false := rfl
example : (plan true true true).handoffPendingRoot := rfl
example : (plan true false true).events.count .frameLeave = 1 := rfl
example : (plan false false true).events.count .frameLeave = 0 := rfl
example : (frameExitEvents true).idxOf .frameLeave < (frameExitEvents true).idxOf .shadowPop := by native_decide
example : (frameExitEvents true).idxOf .shadowPop < (frameExitEvents true).idxOf .returnValue := by native_decide
example : (frameExitEvents false).idxOf .shadowPop < (frameExitEvents false).idxOf .returnValue := by native_decide
example : (plan true true true).events = (plan true true false).events := rfl

end ParserProofs.GCFrameExitPlan
