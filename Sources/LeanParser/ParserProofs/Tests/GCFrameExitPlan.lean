import ParserProofs.CoroutineGC

namespace ParserProofs.GCFrameExitPlan

example : frameExitEvents = [.frameExit, .returnValue] := rfl
example : (plan true false false).events = [.frameExit, .returnValue] := rfl
example : (plan false true true).events = [.frameExit, .returnValue] := rfl
example : (plan true false false).rootFrameExitCount = 1 := rfl
example : (plan false false false).rootFrameExitCount = 0 := rfl

end ParserProofs.GCFrameExitPlan
