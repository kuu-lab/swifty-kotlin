#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TailResultConversionTests {

    @Test(arguments: [
        "kk_op_cast", "kk_op_cast_static", "kk_unbox", "__kk_unbox_int_static",
        "kk_box", "kk_box_long_nonnull", "__kk_box_long_nonnull_static", "kk_int_narrow", "kk_int_narrow_tagged",
        "kk_long_narrow", "kk_long_narrow_tagged",
    ])
    func conversionCallPreservesTailSuspendClassification(conversionName: String) {
        #expect(transparentBody(afterSuspendCallNamed: conversionName))
    }

    @Test(arguments: [
        "kk_op_cas", "kk_unbo", "kk_bo", "kk_int_narro", "kk_long_narro",
        "kk_uint_narrow", "kk_int_to_string", "__kk_box_unknown_static", "__kk_unbox_int",
    ])
    func nearMissCallDoesNotPreserveTailSuspendClassification(conversionName: String) {
        #expect(!transparentBody(afterSuspendCallNamed: conversionName))
    }

    @Test
    func recognizedConversionRejectsUnrelatedArgument() {
        #expect(!transparentBody(afterSuspendCallNamed: "kk_op_cast_static", usesDerivedArgument: false))
    }

    @Test
    func recognizedConversionRejectsMissingResult() {
        #expect(!transparentBody(afterSuspendCallNamed: "kk_op_cast_static", hasResult: false))
    }

    @Test
    func suspendTailCallThroughCastSharesInterceptionInRealLowering() throws {
        let source = """
        suspend fun inner(): Any = 7
        suspend fun tailLeaf(): Int = inner() as Int
        suspend fun caller(): Int = tailLeaf()
        """
        let ctx = try loweringContext(
            from: source,
            moduleName: "TailResultConversionLowering",
            includeStdlib: false
        )
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(callees.contains("kk_op_cast"), "callees: \(callees)")
        #expect(callees.contains("kk_coroutine_call_direct_suspend"), "callees: \(callees)")
        #expect(callees.contains("kk_coroutine_child_share_interception"), "callees: \(callees)")
    }

    private func transparentBody(
        afterSuspendCallNamed conversionName: String,
        usesDerivedArgument: Bool = true,
        hasResult: Bool = true
    ) -> Bool {
        let interner = StringInterner()
        let suspendCallee = interner.intern("inner")
        let conversionCallee = interner.intern(conversionName)
        let suspendResult = KIRExprID(rawValue: 1)
        let convertedResult = KIRExprID(rawValue: 2)
        let unrelatedArgument = KIRExprID(rawValue: 3)
        return CoroutineLoweringPass().isInterceptionTransparentBody(
            originalBody: [
                .call(callee: suspendCallee, arguments: [], result: suspendResult, canThrow: false),
                .call(
                    callee: conversionCallee,
                    arguments: [usesDerivedArgument ? suspendResult : unrelatedArgument],
                    result: hasResult ? convertedResult : nil,
                    canThrow: false
                ),
                .returnValue(hasResult ? convertedResult : suspendResult),
            ],
            interner: interner,
            suspendFunctionSymbols: [],
            suspendFunctionNames: [suspendCallee],
            runtimeSuspendCallNames: []
        )
    }
}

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
        """, includeStdlib: false)
        let function = try findKIRFunction(
            named: "count", in: #require(context.kir), interner: context.interner
        )

        var labels: [Int32] = []
        var jumps: [Int32] = []
        var targets: Set<Int32> = []
        for instruction in function.body {
            switch instruction {
            case let .label(label):
                labels.append(label)
            case let .jump(target):
                targets.insert(target)
                jumps.append(target)
            case let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                targets.insert(target)
            case let .call(symbol, _, _, _, _, _, _, _):
                #expect(symbol != function.symbol)
            default:
                break
            }
        }
        let loopLabel = try #require(labels.first)
        #expect(jumps.filter { $0 == loopLabel }.count == 3)
        #expect(targets.contains { $0 != loopLabel })
        #expect(targets.isSubset(of: labels))
    }
}
#endif
