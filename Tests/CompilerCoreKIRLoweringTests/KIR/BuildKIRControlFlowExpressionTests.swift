#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {
    @Test func testNestedReturnInBothIfElseBranchesDoesNotEmitDeadEpilogue() throws {
        let source = """
        fun pick(flag: Boolean): Int {
            if (flag) {
                return 1
            } else {
                return 2
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "pick", in: module, interner: ctx.interner)

        let returnValues = body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(id) = instruction else { return nil }
            return id
        }
        #expect(returnValues.count == 2, "Expected exactly 2 returnValue instructions (then + else), got \(returnValues.count)")
    }

    @Test func testNestedReturnInWhenBranchDoesNotEmitDeadCopyInstruction() throws {
        let source = """
        fun classify(x: Int): Int {
            when (x) {
                1 -> return 10
                2 -> return 20
                else -> return 30
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "classify", in: module, interner: ctx.interner)

        let returnValues = body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(id) = instruction else { return nil }
            return id
        }
        #expect(returnValues.count >= 3, "Expected at least 3 returnValue instructions for when-branch returns, got \(returnValues.count)")

        var deadCopyAfterReturn = false
        for (index, instruction) in body.enumerated() {
            if case .returnValue = instruction {
                var nextIndex = index + 1
                while nextIndex < body.count {
                    if case .label = body[nextIndex] {
                        nextIndex += 1
                        continue
                    }
                    if case .copy = body[nextIndex] {
                        deadCopyAfterReturn = true
                    }
                    break
                }
            }
        }
        #expect(!(deadCopyAfterReturn), "No dead copy should follow a returnValue in when branches")
    }

    @Test func testBlockExprStopsLoweringAfterNestedReturn() throws {
        let source = """
        fun earlyReturn(flag: Boolean): Int {
            if (flag) {
                return 42
                val x = 99
            }
            return 0
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "earlyReturn", in: module, interner: ctx.interner)

        let has99 = body.contains { instruction in
            guard case let .constValue(_, value) = instruction else { return false }
            if case .intLiteral(99) = value { return true }
            return false
        }
        #expect(!(has99), "Dead code after return in block should not be lowered")
    }

    @Test func testNestedReturnInTryCatchBranchPropagatesCorrectly() throws {
        let runtime = try RuntimeNames()
        let source = """
        fun safeDivide(a: Int, b: Int): Int {
            try {
                return a / b
            } catch (e: Any) {
                return 0
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "safeDivide", in: module, interner: ctx.interner)

        let returnValues = body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(id) = instruction else { return nil }
            return id
        }
        #expect(returnValues.count >= 2, "Expected at least 2 returnValue instructions (try body + catch), got \(returnValues.count)")

        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(
            callees.contains(runtime[.isCancellation]),
            "Try/catch lowering must guard CancellationException with runtime predicate"
        )
        let throwFlags = extractThrowFlags(from: body, interner: ctx.interner)
        #expect(throwFlags[runtime[.isCancellation]]?.allSatisfy { $0 == false } == true)
    }

    @Test func testIfExprLoweringUsesLabelBasedBranching() throws {
        let source = """
        fun branch(flag: Boolean): Int {
            val x = if (flag) 1 else 2
            return x
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "branch", in: module, interner: ctx.interner)
        let hasJump = body.contains { instruction in
            if case .jump = instruction { return true }
            return false
        }
        let hasLabel = body.contains { instruction in
            if case .label = instruction { return true }
            return false
        }
        #expect(hasJump, "if-expr lowering should use jump instructions for branching")
        #expect(hasLabel, "if-expr lowering should use label instructions for branching")
    }

    @Test func testWhenExprLoweringUsesLabelBasedBranching() throws {
        let source = """
        fun pick(x: Int): Int {
            return when (x) {
                1 -> 10
                2 -> 20
                else -> 0
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "pick", in: module, interner: ctx.interner)
        let labelCount = body.filter { instruction in
            if case .label = instruction { return true }
            return false
        }.count
        let jumpCount = body.filter { instruction in
            if case .jump = instruction { return true }
            return false
        }.count
        #expect(labelCount >= 2, "when-expr should have labels for branch dispatch")
        #expect(jumpCount >= 2, "when-expr should have jumps for branch dispatch")
    }

    @Test func testVarargNonTrailingWithNamedTailPacksCorrectly() throws {
        let runtime = try RuntimeNames()
        let source = """
        fun tagged(vararg nums: Int, tail: Int): Int = tail
        fun main() = tagged(10, 20, tail = 99)
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let mainFunction = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            return function.name == KnownCompilerNames(interner: ctx.interner).main ? function : nil
        }.first
        let body = try #require(mainFunction?.body)
        let callNames = extractCallees(from: body, interner: ctx.interner)
        #expect(callNames.contains(runtime[.arrayNew]), "Expected kk_array_new for non-trailing vararg, got: \(callNames)")
        #expect(callNames.contains(runtime[.arraySet]), "Expected kk_array_set for non-trailing vararg, got: \(callNames)")
    }

    @Test func testIfExprUsesControlFlowInsteadOfSelect() throws {
        let source = """
        fun pick(flag: Boolean): Int = if (flag) 1 else 2
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "pick", in: module, interner: ctx.interner)

        let labelCount = body.filter { if case .label = $0 { return true }; return false }.count
        #expect(labelCount >= 2, "ifExpr needs at least elseLabel + endLabel")

        let jumpCount = body.filter { instruction in
            if case .jump = instruction { return true }
            if case .jumpIfEqual = instruction { return true }
            return false
        }.count
        #expect(jumpCount >= 2, "ifExpr needs conditional + unconditional jump")
    }

    @Test func testWhenExprUsesControlFlowInsteadOfSelect() throws {
        let source = """
        fun pick(x: Int): Int = when (x) { 1 -> 10, 2 -> 20, else -> 0 }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "pick", in: module, interner: ctx.interner)

        let labelCount = body.filter { if case .label = $0 { return true }; return false }.count
        #expect(labelCount >= 3, "whenExpr with 2 branches + else needs at least 3 labels")
    }

    @Test func testWhenExprInNotInBranchesEvaluateSubjectExactlyOnce() throws {
        let source = """
        fun subject(): Int = 5
        fun classify(): String {
            return when (subject()) {
                in 1..3 -> "a"
                !in 0..4 -> "b"
                else -> "c"
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "classify", in: module, interner: ctx.interner)

        let subjectCallCount = extractCallees(from: body, interner: ctx.interner)
            .filter { $0 == "subject" }.count
        #expect(
            subjectCallCount == 1,
            "when subject must be lowered once and reused across in/!in branches, got \(subjectCallCount) calls to subject()"
        )
    }
}

extension BuildKIRRegressionTests {

    private static let _sharedDefaultArgsCtx = Result<CompilationContext, any Error> {
        let sources: [String] = [
            """
            package sample0
            fun main0() {
                val parts = "1,2,3".split(",")
                println(parts)
            }
            """,
            """
            package sample1
            fun add1(a: Int, b: Int = 10): Int = a + b
            fun main1() = add1(5, 20)
            """,
            """
            package sample2
            fun withDep2(a: Int, b: Int = a + 1): Int = a + b
            fun main2() = withDep2(10)
            """,
            """
            package sample3
            fun chain3(a: Int = 1, b: Int = a + 10, c: Int = b + 100): Int = a + b + c
            fun main3() = chain3()
            """,
            """
            package sample4
            fun Int.addDefault4(n: Int = this + 1): Int = this + n
            fun main4() = 5.addDefault4()
            """,
            """
            package sample5
            fun compute5(a: Int, b: Int = a + 1): Int = a + b
            fun main5() = compute5(5)
            """,
            """
            package sample6
            fun choose6(flag: Boolean): Int {
                if (flag) {
                    return 1
                }
                return 0
            }
            """,
            """
            package sample7
            fun pick7(flag: Boolean): Int {
                if (flag) {
                    return 1
                } else {
                    return 2
                }
            }
            """,
            """
            package sample8
            fun describe8(x: Int): Int {
                return when (x) {
                    1 -> return 10
                    2 -> return 20
                    else -> 0
                }
            }
            """,
            """
            package sample9
            fun choose9(flag: Boolean): Int {
                if (flag) {
                    return 1
                }
                return 0
            }
            """,
            """
            package sample10
            class Holder {
                val transform: (Int) -> Int = { it + 1 }
            }
            fun use10(h: Holder): Int = h.transform(5)
            """
        ]
        let ctx = makeContextFromSources(sources, includeStdlib: true)
        try runToKIR(ctx)
        return ctx
    }

    private func sharedDefaultArgsCtx() throws -> CompilationContext {
        try Self._sharedDefaultArgsCtx.get()
    }

    @Test
    func testExternalStringStubWithDefaultArgsDoesNotCallDefaultStub() throws {
        let runtime = try RuntimeNames()
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main0", in: module, interner: ctx.interner)
        let callees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(!callees.contains("kk_string_split_flat"), "String.split should no longer lower directly to kk_string_split_flat: \(callees)")
        #expect(
            callees.contains("split") || callees.contains(runtime[.stringSplit]),
            "Expected source-backed String.split path, got: \(callees)"
        )
        #expect(!(callees.contains { $0.contains("split$default") }),
                       "External string stubs must not route through $default: \(callees)")
    }



    @Test
    func testDefaultArgNoStubWhenAllArgsProvided() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main1", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains("add1"), "Expected direct call to add1, got: \(callees)")
        #expect(!(callees.contains("add1$default")), "Should not call stub when all args provided, got: \(callees)")
    }



    @Test
    func testDefaultArgStubBindsPrecedingParameterForDefaultExpression() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main2", in: module, interner: ctx.interner)
        let mainCallees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(mainCallees.contains("withDep2$default"),
                      "Expected call to withDep2$default stub, got: \(mainCallees)")

        let stubSymbol = try defaultStubSymbol(named: "withDep2", in: ctx)
        let stubFunction = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            return function.symbol == stubSymbol ? function : nil
        }.first
        #expect(stubFunction != nil, "Expected withDep2$default stub function")
        if let stub = stubFunction {
            let stubCallees = extractCallees(from: stub.body, interner: ctx.interner)
            #expect(stubCallees.contains("withDep2"),
                          "Stub should call original withDep2, got: \(stubCallees)")
            let hasBinaryAdd = stub.body.contains { instruction in
                guard case let .binary(op, _, _, _) = instruction else { return false }
                return op == .add
            }
            #expect(hasBinaryAdd,
                          "Stub should evaluate default `a + 1` with a binary add instruction")
        }
    }



    @Test
    func testDefaultArgStubEvaluatesMultipleDefaultsLeftToRightWithDependencies() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let stubSymbol = try defaultStubSymbol(named: "chain3", in: ctx)
        let stubFunction = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            return function.symbol == stubSymbol ? function : nil
        }.first
        #expect(stubFunction != nil, "Expected chain3$default stub function")
        if let stub = stubFunction {
            #expect(stub.params.count == 4,
                           "Stub should have 3 original params + mask, got \(stub.params.count)")

            var labelOrder: [Int32] = []
            for instruction in stub.body {
                if case let .label(id) = instruction {
                    labelOrder.append(id)
                }
            }
            #expect(labelOrder.count == 6,
                           "Expected 6 labels (2 per default param), got \(labelOrder.count)")
            for i in 1 ..< labelOrder.count {
                #expect(labelOrder[i] > labelOrder[i - 1],
                                     "Labels must be ascending for left-to-right evaluation")
            }
        }
    }



    @Test
    func testDefaultArgStubBindsReceiverForExtensionFunctionDefault() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main4", in: module, interner: ctx.interner)
        let mainCallees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(mainCallees.contains("addDefault4$default"),
                      "Expected call to addDefault4$default stub, got: \(mainCallees)")

        let stubSymbol = try defaultStubSymbol(named: "addDefault4", in: ctx)
        let stubFunction = findAllKIRFunctions(in: module).compactMap { function -> KIRFunction? in
            return function.symbol == stubSymbol ? function : nil
        }.first
        #expect(stubFunction != nil, "Expected addDefault4$default stub function")
        if let stub = stubFunction {
            #expect(stub.params.count >= 3,
                                        "Stub should have receiver + param + mask, got \(stub.params.count)")
            let stubCallees = extractCallees(from: stub.body, interner: ctx.interner)
            #expect(stubCallees.contains("addDefault4"),
                          "Stub should call original addDefault4, got: \(stubCallees)")
        }
    }



    @Test
    func testDefaultArgCallerDoesNotLowerDefaultExpressionDirectly() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let mainBody = try findKIRFunctionBody(named: "main5", in: module, interner: ctx.interner)
        let mainCallees = extractCallees(from: mainBody, interner: ctx.interner)
        #expect(mainCallees.contains("compute5$default"),
                      "Caller should route to compute5$default, got: \(mainCallees)")

        let callerHasBinaryAdd = mainBody.contains { instruction in
            guard case let .binary(op, _, _, _) = instruction else { return false }
            return op == .add
        }
        #expect(!(callerHasBinaryAdd),
                       "Caller must not directly evaluate the default expression (binary add)")
    }



    @Test
    func testNestedReturnInsideIfBranchEmitsReturnValueInstruction() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "choose6", in: module, interner: ctx.interner)
        let returnValues = body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(id) = instruction else { return nil }
            return id
        }
        #expect(returnValues.count >= 2, "Expected at least 2 returnValue instructions (if-branch + fallthrough), got \(returnValues.count)")
    }



    @Test
    func testNestedReturnInsideBothIfElseBranchesEmitsReturnValues() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "pick7", in: module, interner: ctx.interner)
        let returnValues = body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(id) = instruction else { return nil }
            return id
        }
        #expect(returnValues.count >= 2, "Expected at least 2 returnValue instructions (then-branch + else-branch), got \(returnValues.count)")
    }



    @Test
    func testNestedReturnInsideWhenBranchEmitsReturnValueInstruction() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "describe8", in: module, interner: ctx.interner)
        let returnValues = body.compactMap { instruction -> KIRExprID? in
            guard case let .returnValue(id) = instruction else { return nil }
            return id
        }
        #expect(returnValues.count >= 2, "Expected at least 2 returnValue instructions for when-branch returns, got \(returnValues.count)")
    }



    @Test
    func testNestedReturnInIfBranchDoesNotEmitDeadCopyInstruction() throws {
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "choose9", in: module, interner: ctx.interner)

        var foundReturnInBranch = false
        var deadCopyAfterReturn = false
        for (index, instruction) in body.enumerated() {
            if case .returnValue = instruction {
                foundReturnInBranch = true
                var nextIndex = index + 1
                while nextIndex < body.count {
                    if case .label = body[nextIndex] {
                        nextIndex += 1
                        continue
                    }
                    if case .copy = body[nextIndex] {
                        deadCopyAfterReturn = true
                    }
                    break
                }
            }
        }
        #expect(foundReturnInBranch, "Expected returnValue in if-branch")
        #expect(!(deadCopyAfterReturn), "No dead copy should follow a returnValue instruction in a terminated branch")
    }



    @Test
    func testFunctionTypedMemberPropertyCallLowersToRuntimeInvoke() throws {
        let runtime = try RuntimeNames()
        let ctx = try sharedDefaultArgsCtx()

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "use10", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(
            callees.contains(runtime[.functionInvoke]),
            "Expected runtime invoke callee 'kk_function_invoke', got: \(callees)"
        )
        #expect(
            !(callees.contains("transform")),
            "Function-typed property calls must not emit a bare 'transform' call, got: \(callees)"
        )
        #expect(
            !(callees.contains("invoke")),
            "Function-typed property calls must not be rewritten to 'invoke'."
        )
    }

}
#endif
