import ParserProofs.Runtime.CoroutineGCRuntime
import ParserProofs.Runtime.FlowArgumentClosureScan
import ParserProofs.Runtime.ImplicitItUsage

namespace ParserProofs.Tests.RuntimeRowDecoders

open ParserProofs.Runtime

-- A zero-row graph and a multi-row graph with ordered/duplicate successors.
#guard CoroutineReachabilityScan.decodeGraph #[0] == some #[]
#guard CoroutineReachabilityScan.decodeGraph #[3, 3, 2, 1, 2, 0, 0] == some #[[2, 1, 2], [], []]
#guard (CoroutineReachabilityScan.run ⟨#[2, 3, 1, 0]⟩).valid == 0
private def outOfBoundsBlock := CoroutineReachabilityScan.run ⟨#[1, 1, 1]⟩
#guard outOfBoundsBlock.valid == 0 && outOfBoundsBlock.order == #[]
#guard (CoroutineReachabilityScan.run ⟨#[1, 0, 9]⟩).valid == 0

-- Both tables advance the cursor. Reachable nodes keep ascending output order.
private def twoTables : FlowArgumentClosureScan.Result :=
  FlowArgumentClosureScan.run ⟨#[3, 1, 2, 0, 0, 1, 1, 0, 1, 0, 0]⟩
#guard twoTables.valid == 1 && twoTables.nodes == #[0, 1, 2]
#guard (FlowArgumentClosureScan.run ⟨#[0, 0]⟩).valid == 1
#guard (FlowArgumentClosureScan.run ⟨#[1, 0, 0]⟩).valid == 0
private def outOfBoundsWrite := FlowArgumentClosureScan.run ⟨#[1, 0, 0, 1, 1]⟩
#guard outOfBoundsWrite.valid == 0 && outOfBoundsWrite.nodes == #[]
#guard (FlowArgumentClosureScan.run ⟨#[1, 0, 0, 0, 0]⟩).valid == 0

-- A block root with one child (an `it` reference).
private def nestedItRef : ImplicitItUsage.Result :=
  ImplicitItUsage.run ⟨#[2, 33, 0, 1, 1, 2, 1, 0]⟩
#guard nestedItRef.valid == 1 && nestedItRef.usesImplicitIt == 1
#guard (ImplicitItUsage.run ⟨#[1, 2, 0, 0]⟩).valid == 1
#guard (ImplicitItUsage.run ⟨#[1, 2, 0]⟩).valid == 0
#guard (ImplicitItUsage.run ⟨#[1, 2, 0, 1, 0]⟩).valid == 0
#guard (ImplicitItUsage.run ⟨#[2, 33, 0, 1, 2, 2, 1, 0]⟩).valid == 0
#guard (ImplicitItUsage.run ⟨#[1, 2, 0, 0, 42]⟩).valid == 0

end ParserProofs.Tests.RuntimeRowDecoders
