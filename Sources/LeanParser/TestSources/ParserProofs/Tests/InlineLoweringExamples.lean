import ParserProofs.InlineLowering
import ParserProofs.Runtime.InlineLoweringRuntime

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

namespace ParserProofs.Tests.InlinePrimitiveInvokeResultsWire

open ParserProofs.Runtime.InlinePrimitiveInvokeResultsFFI

private def absent : UInt64 := 0xffffffffffffffff

#guard (run ⟨#[]⟩).valid == 1
#guard (run ⟨#[0]⟩).valid == 0
#guard (run ⟨#[5, 0, 0, absent, absent]⟩).valid == 0
#guard (run ⟨#[0, absent, 0, absent, absent]⟩).valid == 0
#guard (run ⟨#[0, 11, absent, absent, 42, 3, 12, 11, absent, absent]⟩).words == #[12, 42]
#guard (run ⟨#[3, 12, absent, absent, 42, 4, 12, absent, absent, absent]⟩).words.isEmpty

end ParserProofs.Tests.InlinePrimitiveInvokeResultsWire
