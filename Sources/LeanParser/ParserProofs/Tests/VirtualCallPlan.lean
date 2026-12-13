import ParserProofs.SemaOverrideDispatch

namespace ParserProofs.VirtualCallPlan.Tests
open ParserProofs.VirtualCallPlan

example : (plan 3 (.vtable 7) true).argumentPositions = [0, 1, 2] := rfl

end ParserProofs.VirtualCallPlan.Tests
