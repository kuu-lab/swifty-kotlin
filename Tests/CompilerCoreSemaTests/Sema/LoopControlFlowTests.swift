@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct LoopBreakDefiniteAssignmentTests {
    @Test
    func loopEntryPreservesExistingStacksAndBothLabelReads() {
        let fixture = makeTypeCheckFixture()
        var ctx = fixture.makeInferenceContext()
        let outer = fixture.interner.intern("outer")
        let first = fixture.interner.intern("first")
        let second = fixture.interner.intern("second")
        let outerFlow = LoopControlFlowInferenceScope(label: outer)
        ctx.loopLabelStack = [outer]
        ctx.loopFlowScopes = [outerFlow]
        var reads = 0
        func readLabel() -> InternedString? {
            reads += 1
            return reads == 1 ? first : second
        }
        let (labels, flows, innerFlow) = fixture.driver.controlFlowChecker.loopEntryStacks(
            label: readLabel(), ctx: ctx
        )
        #expect(reads == 2)
        #expect(labels == [outer, first])
        #expect(flows.count == 2)
        #expect(flows.first === outerFlow)
        #expect(flows.last === innerFlow)
        #expect(innerFlow.label == second)
        #expect(ctx.loopLabelStack == [outer])
        #expect(ctx.loopFlowScopes.count == 1)

        let (unlabeled, unlabeledFlows, unlabeledFlow) = fixture.driver.controlFlowChecker.loopEntryStacks(
            label: nil, ctx: ctx
        )
        #expect(unlabeled == [outer])
        #expect(unlabeledFlows.last === unlabeledFlow)
        #expect(unlabeledFlow.label == nil)
    }

    @Test
    func acceptsAssignmentOnEveryBreakExitFromDoWhileTrue() throws {
        try check("""
        var field: Int = 0
        fun next(): Int {
            return ++field
        }
        fun box(): String {
            val task: String
            do {
                if (next() % 2 == 0) {
                    task = "OK"
                    break
                }
            } while (true)
            return task
        }
        """, expectedErrorCode: nil)
    }

    @Test
    func acceptsAssignmentOnBothConditionalBreakExits() throws {
        try check("""
        fun shouldBreak(): Boolean = true
        fun box(): String {
            val task: String
            do {
                if (shouldBreak()) {
                    task = "OK"
                    break
                } else {
                    task = "OK"
                    break
                }
            } while (true)
            return task
        }
        """, expectedErrorCode: nil)
    }

    @Test
    func rejectsBreakExitWithoutAssignment() throws {
        try check("""
        fun shouldBreak(): Boolean = true
        fun box(): String {
            val task: String
            do {
                if (shouldBreak()) break
                task = "OK"
            } while (true)
            return task
        }
        """, expectedErrorCode: "KSWIFTK-SEMA-0031")
    }

    @Test
    func rejectsNormalDoWhileExitWithoutAssignment() throws {
        try check("""
        fun shouldBreak(): Boolean = true
        fun box(): String {
            val task: String
            do {
                if (shouldBreak()) {
                    task = "OK"
                    break
                }
            } while (shouldBreak())
            return task
        }
        """, expectedErrorCode: "KSWIFTK-SEMA-0031")
    }

    @Test
    func breakAssignmentDoesNotPermitValReassignment() throws {
        try check("""
        fun box(): String {
            val task: String
            do {
                task = "OK"
                break
            } while (true)
            task = "again"
            return task
        }
        """, expectedErrorCode: "KSWIFTK-SEMA-0014")
    }

    @Test
    func acceptsAssignmentOnBreakExitFromWhileTrue() throws {
        try check("""
        fun box(): String {
            var n: Int
            while (true) {
                n = 5
                if (n < 1) continue else break
            }
            return if (n == 5) "OK" else "fail"
        }
        """, expectedErrorCode: nil)
    }

    @Test
    func acceptsAssignmentOnBothConditionalBreakExitsFromWhileTrue() throws {
        try check("""
        fun shouldBreak(): Boolean = true
        fun box(): String {
            val task: String
            while (true) {
                if (shouldBreak()) {
                    task = "OK"
                    break
                } else {
                    task = "OK"
                    break
                }
            }
            return task
        }
        """, expectedErrorCode: nil)
    }

    @Test
    func rejectsBreakExitWithoutAssignmentFromWhileTrue() throws {
        try check("""
        fun shouldBreak(): Boolean = true
        fun box(): String {
            val task: String
            while (true) {
                if (shouldBreak()) break
                task = "OK"
            }
            return task
        }
        """, expectedErrorCode: "KSWIFTK-SEMA-0031")
    }

    @Test
    func rejectsNormalWhileExitWithoutAssignment() throws {
        try check("""
        fun shouldBreak(): Boolean = true
        fun box(): String {
            val task: String
            while (shouldBreak()) {
                task = "OK"
                break
            }
            return task
        }
        """, expectedErrorCode: "KSWIFTK-SEMA-0031")
    }

    @Test
    func whileTrueBreakAssignmentDoesNotPermitValReassignment() throws {
        try check("""
        fun box(): String {
            val task: String
            while (true) {
                task = "OK"
                break
            }
            task = "again"
            return task
        }
        """, expectedErrorCode: "KSWIFTK-SEMA-0014")
    }

    private func check(_ source: String, expectedErrorCode: String?) throws {
        let expectations: [ExpectedDiagnostic] = expectedErrorCode.map {
            [.error($0, atLeast: true)]
        } ?? []
        let ctx = try semaContext(from: source, expecting: expectations, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        if let expectedErrorCode {
            #expect(errors.contains { $0.code == expectedErrorCode }, "\(source): \(errors)")
        } else {
            #expect(errors.isEmpty, "\(source): \(errors)")
        }
    }
}

@Suite
struct ForLoopMemberExtensionResolutionTests {
    private func makeContext(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        return makeContextFromSource(source, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test
    func rejectsInaccessibleMemberExtensionConvention() throws {
        let ctx = makeContext("""
        class It {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 1
        }
        class C
        class X {
            private operator fun C.iterator(): It = It()
        }
        class Y {
            fun test(x: X) {
                with(x) {
                    for (item in C()) {}
                }
            }
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0172" }, "\(errors)")
    }

    @Test
    func rejectsInapplicableMemberExtensionConvention() throws {
        let ctx = makeContext("""
        class It {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 1
        }
        class C
        class Other
        class X {
            operator fun Other.iterator(): It = It()
            fun test() {
                for (item in C()) {}
            }
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0172", "\(errors)")
    }

    @Test
    func reportsAmbiguousMemberExtensionIteratorCandidates() throws {
        let ctx = makeContext("""
        interface Left
        interface Right
        class C : Left, Right
        class It {
            operator fun hasNext(): Boolean = false
            operator fun next(): Int = 1
        }
        class X {
            operator fun Left.iterator(): It = It()
            operator fun Right.iterator(): It = It()
            fun test() {
                for (item in C()) {}
            }
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0003", "\(errors)")
    }
}

/// KUU-3138: an explicit type on a for-loop variable must accept the
/// iterator element type; kotlinc reports an initializer type mismatch.
@Suite
struct ForLoopVariableTypeAnnotationTests {
        @Test(arguments: [
        "fun main() { for (c: Int in \"abc\") println(c) }",
        "fun main() { for (c: Double in \"abc\") println(c) }",
        "fun main() { for (x: String in listOf(1, 2)) println(x) }",
        "fun main() { for (c: CharSequence in \"abc\") println(c) }",
    ])
    func mismatchedLoopVariableTypeIsRejected(_ source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0468", in: ctx)
    }

    @Test(arguments: [
        "fun main() { for (c: Char in \"abc\") println(c) }",
        "fun main() { for (c: Any in \"abc\") println(c) }",
        "fun main() { for (c in \"abc\") println(c) }",
        "fun main() { for (x: Number in listOf(1, 2)) println(x) }",
        "fun main() { for (i: Int in 1..3) println(i) }",
    ])
    func matchingOrSupertypeLoopVariableTypeIsAccepted(_ source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0468", in: ctx)
    }

    @Test
    func annotationBeforeLoopVariablePreservesBindingAndAnnotation() throws {
        let ctx = try semaContext(from: #"""
        fun main() {
            for (@Suppress("p") i in 1..3) {
                i
            }
        }
        """#, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let loopIndex = try #require(ast.arena.exprs.indices.first { index in
            guard isUserSourceExpr(ExprID(rawValue: Int32(index)), in: ctx) else { return false }
            if case .forExpr = ast.arena.exprs[index] { return true }
            return false
        })
        let loopID = ExprID(rawValue: Int32(loopIndex))
        guard case let .forExpr(loopVariable, _, _, _, _) = ast.arena.expr(loopID) else {
            Issue.record("Expected a for-loop expression")
            return
        }
        #expect(loopVariable.map { ctx.interner.resolve($0) } == "i")
        #expect(ast.arena.expressionAnnotations(for: loopID).map(\.name) == ["Suppress"])
        #expect(ast.arena.expressionAnnotations(for: loopID).first?.arguments == [#""p""#])

        let bodyReferenceIndex = try #require(ast.arena.exprs.indices.first { index in
            guard isUserSourceExpr(ExprID(rawValue: Int32(index)), in: ctx),
                  case let .nameRef(name, _) = ast.arena.exprs[index]
            else { return false }
            return ctx.interner.resolve(name) == "i"
        })
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(bodyReferenceIndex))) != nil)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0013" && $0.message.contains("Unresolved local variable 'i'")
        })
    }
}

@Suite
struct ForLoopTopLevelExtensionResolutionTests {
    @Test
    func acceptsTopLevelExtensionIteratorOperator() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
            class Values(val value: String)
            operator fun Values.iterator(): Iterator<String> = object : Iterator<String> {
                var count = 0
                override fun hasNext(): Boolean = count < 2
                override fun next(): String { count++; return value }
            }
            fun test(values: Values) {
                for (value in values) { println(value) }
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
