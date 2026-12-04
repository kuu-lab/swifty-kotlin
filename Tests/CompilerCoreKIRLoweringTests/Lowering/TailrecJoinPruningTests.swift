#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TailrecJoinPruningTests {
    @Test
    func convergesAfterRemovingDeadBranchesAndPreservesLiveTargetsAndMarkers() throws {
        let value = KIRExprID(rawValue: 0)
        let branchToLiveLabel = KIRInstruction.jumpIfEqual(lhs: value, rhs: value, target: -1)
        let conditionalReturn = KIRInstruction.returnIfEqual(lhs: value, rhs: value)
        let liveNullBranch = KIRInstruction.jumpIfNotNull(value: value, target: Int32.min)
        let instructions: [KIRInstruction] = [
            .beginBlock,
            branchToLiveLabel,
            conditionalReturn,
            .returnUnit,
            .beginBlock,
            .jump(10),
            .endBlock,
            .label(10),
            .jumpIfNotNull(value: value, target: 20),
            .returnValue(value),
            .label(20),
            .nop,
            .returnUnit,
            .label(-1),
            liveNullBranch,
            .rethrow(value: value),
            .nop,
            .label(Int32.min),
            .jump(-1),
            .endBlock,
        ]
        let expected: [KIRInstruction] = [
            .beginBlock,
            branchToLiveLabel,
            conditionalReturn,
            .returnUnit,
            .beginBlock,
            .endBlock,
            .label(-1),
            liveNullBranch,
            .rethrow(value: value),
            .label(Int32.min),
            .jump(-1),
            .endBlock,
        ]

        let pruned = try #require(TailrecLoweringPlanner.pruneUnreachableJoins(instructions))
        #expect(pruned == expected)
        #expect(TailrecLoweringPlanner.pruneUnreachableJoins(pruned) == expected)
    }

    @Test
    func lowersNestedWhenAndIfBranchesWithLiveJoinTargets() throws {
        let context = try loweringContext(from: """
        tailrec fun count(n: Int, acc: Int): Int = when {
            n <= 0 -> acc
            n % 2 == 0 -> if (acc > 0) count(n - 1, acc + 2) else count(n - 2, acc + 3)
            else -> if (acc < 0) -1 else count(n - 1, acc + 1)
        }
        """)
        let function = try findKIRFunction(
            named: "count", in: #require(context.kir), interner: context.interner
        )

        var labels: Set<Int32> = []
        var targets: Set<Int32> = []
        var loopJumps = 0
        for instruction in function.body {
            switch instruction {
            case let .label(label):
                labels.insert(label)
            case let .jump(target):
                targets.insert(target)
                if target >= tailrecLoopLabelBase { loopJumps += 1 }
            case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                targets.insert(target)
            case let .call(symbol, _, _, _, _, _, _, _):
                #expect(symbol != function.symbol)
            default:
                break
            }
        }
        #expect(loopJumps == 3)
        #expect(targets.contains { $0 < tailrecLoopLabelBase })
        #expect(targets.isSubset(of: labels))
    }
}
#endif
