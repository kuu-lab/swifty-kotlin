import ParserProofs.VirtualCallPlan

namespace ParserProofs.VirtualCallPlan.Tests
open ParserProofs.VirtualCallPlan

example : (plan 3 (.vtable 7) true).selector = .vtable 7 := rfl
example : (plan 3 (.vtable 7) true).argumentPositions = [0, 1, 2] := rfl
example : (plan 3 (.vtable 7) true).thrownChannelPosition = some 3 := rfl
example : (plan 2 (.itable 4 5) false).selector = .itable 4 5 := rfl
example : (plan 2 (.itable 4 5) false).thrownChannelPosition = none := rfl
example : (plan 1 (.itableDynamic 9 2) true).argumentPositions.head? = some 0 := rfl

end ParserProofs.VirtualCallPlan.Tests
