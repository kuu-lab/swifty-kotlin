#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct AssertionHelperRegressionTests {
    @Test func forwardConjunctiveContractsNarrowBothArguments() throws {
        let declarations = """
        import kotlin.contracts.*
        fun caller(a: String?, b: String?) {
            if (both(a, b)) return
            println(a.length + b.length)
        }
        @OptIn(ExperimentalContracts::class)
        fun both(a: String?, b: String?): Boolean {
            contract { returns(false) implies (a != null && b != null) }
            return a == null || b == null
        }
        """
        let ctx = try semaContext(from: declarations, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func disjunctiveContractsDoNotNarrowBothArguments() throws {
        let ctx = try semaContext(from: """
        import kotlin.contracts.*
        @OptIn(ExperimentalContracts::class)
        fun either(a: String?, b: String?) {
            contract { returns() implies (a != null || b != null) }
        }
        fun caller(a: String?, b: String?) {
            either(a, b)
            println(a.length + b.length)
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" })
    }

    @Test func genericExtensionReferencesInferFromExplicitReceiver() throws {
        let ctx = try semaContext(from: """
        fun <T> probe(array: Array<T>, value: T) {
            val contains: (Array<T>, T) -> Boolean = Array<T>::contains
            val stringify: (Array<*>?) -> String = Array<*>?::contentToString
            val equal: (Array<*>?, Array<*>?) -> Boolean = Array<*>?::contentEquals
            contains(array, value)
            stringify(null)
            equal(array, null)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func lexicalExtensionFunctionValueOutranksPackageExtension() throws {
        let ctx = try semaContext(from: """
        fun <R, V> probe(array: R, element: V, contains: R.(V) -> Boolean): Boolean {
            return array.contains(element)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression,
                  name == ctx.interner.intern("contains")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.contains { sema.bindings.callableValueCallBinding(for: $0)?.extensionCallableExpr != nil })
    }

    @Test func callableReferencesKeepFunctionTypeForExplicitInvoke() throws {
        let ctx = try semaContext(from: """
        fun increment(value: Int): Int = value + 1
        fun probe() {
            println(::increment.invoke(1))
            println(IntArray::get.invoke(intArrayOf(7), 0))
            println(arrayOf(42)::get.invoke(0))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func expectedFunctionTypeCanWidenCovariantReceiverParameter() throws {
        let ctx = try semaContext(from: """
        fun <T> List<T>.choose(value: T): T = value
        fun probe() {
            val bound: (Any) -> Any = listOf("a")::choose
            val unbound: (List<String>, Any) -> Any = List<String>::choose
            bound(42)
            unbound(listOf("a"), 42)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func invariantReceiverParameterCannotBeWidened() throws {
        let ctx = try semaContext(from: """
        fun <T> Array<T>.choose(value: T): T = value
        fun probe() { val bound: (Any) -> Any = arrayOf("a")::choose }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func starProjectionUsesInstantiatedDependentUpperBound() throws {
        let ctx = try semaContext(from: """
        class Dep<A, B : A>
        class Bounded<T : Number>
        fun widen(value: Dep<String, *>): Dep<String, out String> = value
        fun bound(value: Bounded<*>): Bounded<out Number> = value
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func starProjectionUpperBoundSurvivesCovariantSupertypeLifting() throws {
        let ctx = try semaContext(from: """
        interface B<out S : Any, out T : Any> {
            val x: S
            fun foo(): String
        }
        class C<out S : Any, out T : Any>(override val x: S) : B<S, T> {
            override fun foo() = "OK"
        }
        fun box(): String {
            val broad: C<*, *> = C<Int, String>(1)
            val b: B<Any, Any> = broad
            return b.foo()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func starProjectionSupertypeLiftingKeepsNarrowUpperBound() throws {
        let ctx = try semaContext(from: """
        interface Base<out T> { val value: T }
        interface Marker
        class Narrow<out T : Marker>(override val value: T) : Base<T>
        fun probe() {
            val narrow: Narrow<*> = Narrow<MarkerImpl>(MarkerImpl())
            val narrowBase: Base<Marker> = narrow
            println(narrowBase.value)
        }
        class MarkerImpl : Marker
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func starProjectionDoesNotCaptureAnUnrelatedTypeParameter() throws {
        let ctx = try semaContext(from: """
        class Dep<A, B : A> {
            fun bad(value: Dep<Any?, *>): Dep<Any?, out A> = value
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func starProjectionDoesNotUseALowerBoundAsAnUpperBound() throws {
        let ctx = try semaContext(from: """
        class Dep<A, B : A>
        fun bad(value: Dep<in String, *>): Dep<in String, out String> = value
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func inapplicableLexicalFunctionValueKeepsPackageExtensionAvailable() throws {
        let ctx = try semaContext(from: """
        fun wrongReceiver(contains: String.(Int) -> Boolean) = intArrayOf(1).contains(1)
        fun wrongArity(contains: IntArray.() -> Boolean) = intArrayOf(1).contains(1)
        fun wrongArgument(contains: IntArray.(String) -> Boolean) = intArrayOf(1).contains(1)
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func inapplicableLexicalLambdaShapeKeepsPackageExtensionAvailable() throws {
        let ctx = try semaContext(from: """
        fun String.pick(block: (Int, Int) -> Int) = block(2, 3)
        fun probe() {
            val pick: String.((Int) -> Int) -> Int = { it(7) }
            println("a".pick { a, b -> a + b })
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func precollectionDoesNotDuplicateCallsInPlaceMetadata() throws {
        let ctx = try semaContext(from: """
        import kotlin.contracts.*
        @OptIn(ExperimentalContracts::class)
        inline fun once(block: () -> Unit) {
            contract { callsInPlace(block, InvocationKind.EXACTLY_ONCE) }
            block()
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let symbol = try #require(ctx.symbol("once"))
        #expect(sema.symbols.contractCallsInPlaceEffects(for: symbol).count == 1)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func assertIsNotDoesNotIntroduceAnUpstreamAbsentContract() throws {
        let ctx = try semaContext(from: """
        import kotlin.test.*
        fun probe(value: Any?) {
            assertIsNot<Int>(value)
            println(value.length)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols.lookupAll(fqName: [
            ctx.interner.intern("kotlin"), ctx.interner.intern("test"), ctx.interner.intern("assertIsNot"),
        ])
        #expect(!symbols.isEmpty)
        #expect(symbols.allSatisfy { sema.symbols.contractImplicationEffects(for: $0).isEmpty })
    }

    @Test func contractNarrowingInElseBranchSurvivesInterveningCheckCall() throws {
        let ctx = try semaContext(from: """
        interface S
        interface B : S
        class RB : B
        class C(val tag: Int, var p: Long) : S { var closed = false }
        fun probe(s: S) {
            if (s is RB) {
            } else {
                require(s is C)
                check(!s.closed)
                s.p = 1
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func contractNarrowingInElseBranchSurvivesSecondContractCall() throws {
        let ctx = try semaContext(from: """
        interface S
        interface B : S
        class RB : B
        class C(val tag: Int, var p: Long) : S { var closed = false }
        fun probe(s: S) {
            if (s is RB) {
            } else {
                require(s is C)
                require(s.tag == 0)
                s.p = 1
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func contractNarrowingInElseBranchSurvivesNestedIf() throws {
        let ctx = try semaContext(from: """
        interface S
        interface B : S
        class RB : B
        class C(val tag: Int, var p: Long) : S { var closed = false }
        fun probe(s: S, flag: Boolean) {
            if (s is RB) {
            } else {
                require(s is C)
                if (flag) {
                    s.p = 1
                }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func mutableLocalReassignmentStillDropsContractNarrowing() throws {
        let ctx = try semaContext(from: """
        interface S
        interface B : S
        class RB : B
        class C(val tag: Int, var p: Long) : S { var closed = false }
        fun probe(s: S, other: S) {
            var x: S = s
            if (x is RB) {
            } else {
                require(x is C)
                x = other
                x.p = 1
            }
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
    }
}

@Suite
struct Bug218PrivateTopLevelConflictTests {
    @Test
    func testPrivateTopLevelFunctionsInDifferentFilesDoNotConflictOrMerge() throws {
        let sources = [
            """
            package demo

            private fun helper(): Int = 1
            fun callFromA(): Int = helper()
            """,
            """
            package demo

            private fun helper(): Int = 2
            fun callFromB(): Int = helper()
            """,
        ]

        let ctx = try semaContext(from: sources, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics")

        let sema = try #require(ctx.sema)
        let helperFQName = [
            ctx.interner.intern("demo"),
            ctx.interner.intern("helper"),
        ]
        let helperSymbols = sema.symbols.lookupAll(fqName: helperFQName)
            .filter { sema.symbols.symbol($0)?.kind == .function }
        #expect(helperSymbols.count == 2, "Expected one helper symbol per source file")

        let helperFileIDs = Set(helperSymbols.compactMap { sema.symbols.sourceFileID(for: $0) })
        #expect(helperFileIDs.count == 2, "Expected distinct source-file identities")

        let boundHelperSymbols = Set(
            sema.bindings.callBindings.values
                .map(\.chosenCallee)
                .filter { helperSymbols.contains($0) }
        )
        #expect(
            boundHelperSymbols == Set(helperSymbols),
            "Each file-local call should bind to its own helper symbol"
        )
    }

    @Test
    func testPrivateTopLevelFunctionsInSameFileStillConflict() throws {
        let source = """
        package demo

        private fun helper(): Int = 1
        private fun helper(): Int = 2
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
    }

    @Test
    func testPublicTopLevelFunctionsAcrossFilesStillConflict() throws {
        let sources = [
            """
            package demo
            fun helper(): Int = 1
            """,
            """
            package demo
            fun helper(): Int = 2
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
    }

    @Test
    func testInternalTopLevelFunctionsAcrossFilesStillConflict() throws {
        let sources = [
            """
            package demo
            internal fun helper(): Int = 1
            """,
            """
            package demo
            internal fun helper(): Int = 2
            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0001", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0001" })
    }
}

@Suite
struct Bug219GenericLambdaMemberResolutionTests {
    @Test func testConcreteMemberCallInfersNestedLambdaReturnTypeParameter() throws {
        let source = """
        class Sample(val suffix: String) {
            fun describeList(): List<String> = listOf(suffix)
        }

        fun <R> apply(block: () -> List<R>): List<R> = block()
        fun <R> applyRelated(value: R, block: (R) -> List<R>): List<R> = block(value)

        fun probe(): List<String> {
            val sample = Sample("x")
            val result = apply { sample.describeList() }
            val relatedResult = applyRelated("related") { sample.describeList() }
            return result + relatedResult
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testPrimitiveAndFunctionValueControlsRemainValid() throws {
        let source = """
        fun <T, R> apply(value: T, block: (T) -> R): R = block(value)

        fun probe(): Int {
            val increment: (Int) -> Int = { it.plus(1) }
            return apply(1) { increment(it) }
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}
#endif
