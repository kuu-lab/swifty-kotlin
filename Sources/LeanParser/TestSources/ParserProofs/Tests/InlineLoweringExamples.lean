import ParserProofs.InlineLowering

namespace ParserProofs.Tests.InlineLoweringExamples

open ParserProofs.InlineExprAliasResolution

example : resolve #[1, 2] 0 = 1 := by
  decide +kernel

-- A long acyclic chain ends at its terminal successor.
example : resolve #[1, 2, 3, 4, 5, 6, 7, 8, 9] 0 = 8 := by
  decide +kernel

-- A two-node cycle first revisits whichever node started the walk.
example : resolve #[1, 0] 0 = 0 := by
  decide +kernel

example : resolve #[1, 0] 1 = 1 := by
  decide +kernel

-- A tail enters a three-node cycle, whose first repeated member is the entry.
example : resolve #[1, 2, 3, 1, 4] 0 = 1 := by
  decide +kernel

example : resolve #[1, 2, 3, 1, 4] 2 = 2 := by
  decide +kernel

-- Guarded calls keep their local exception slot. A terminal rethrow,
-- even in nested cleanup, must be routed to the enclosing caller.
example :
    routeScan [.beginGuard, .callUnprotected, .beginGuard, .rethrow, .endGuard,
      .virtualUnprotected, .endGuard, .callUnprotected] 0 =
      [.pass, .pass, .pass, .routeRethrow, .pass, .pass, .pass, .routeCall] := by
  decide +kernel

end ParserProofs.Tests.InlineLoweringExamples
