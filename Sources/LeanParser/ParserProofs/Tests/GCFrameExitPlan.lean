import ParserProofs.GCFrameExitPlan

namespace ParserProofs.GCFrameExitPlan

example : frameExitEvents true = [.frameLeave, .shadowPop, .stackTraceExit, .returnValue] := rfl
example : frameExitEvents false = [.shadowPop, .stackTraceExit, .returnValue] := rfl

end ParserProofs.GCFrameExitPlan
