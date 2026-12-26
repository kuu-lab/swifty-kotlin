@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct LocalFlowStateTests {}

extension LocalFlowStateTests {

    @Test(arguments: [
        "val box = Outer(Inner(input))",
        "var box = Outer(Inner(input))",
        "val box: Outer; box = Outer(Inner(input))",
    ])
    func inheritsVariableAndMemberFactsInTheSameLocalFunction(declaration: String) throws {
        _ = try semaContext(from: """
        val top: String? = "top"
        class Inner(val leaf: String?)
        class Outer(val middle: Inner)
        fun enclosing(input: String?) {
            \(declaration)
            if (top != null) {
                if (box.middle.leaf != null) {
                    fun nested(): String {
                        val first: String = top
                        return box.middle.leaf
                    }
                    nested()
                }
            }
        }
        """, includeStdlib: false)
    }

    @Test(arguments: [
        "class Outer(var middle: Inner)",
        "class Outer(private val source: Inner) { val middle: Inner get() = source }",
    ])
    func rejectsAnUnstableIntermediateProperty(declaration: String) throws {
        _ = try semaContext(from: """
        class Inner(val leaf: String?)
        \(declaration)
        fun enclosing(box: Outer) {
            if (box.middle.leaf != null) {
                fun nested(): String = box.middle.leaf
                nested()
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0469", containing: "Return type mismatch")], includeStdlib: false)
    }

    @Test func rejectsMemberFactsAfterACapturedReceiverWrite() throws {
        _ = try semaContext(from: """
        class Inner(val leaf: String?)
        class Outer(val middle: Inner)
        fun enclosing(input: String?) {
            var box = Outer(Inner(input))
            val update: () -> Unit = { box = Outer(Inner(null)) }
            if (box.middle.leaf != null) {
                fun nested(): String = box.middle.leaf
                update()
                nested()
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0469", containing: "Return type mismatch")], includeStdlib: false)
    }

    @Test func rejectsAReadOfAnUninitializedCapturedLocal() throws {
        _ = try semaContext(from: """
        class Box
        fun enclosing() {
            val box: Box
            fun nested(): Box = box
            nested()
            box = Box()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0031", containing: "'box' must be initialized")], includeStdlib: false)
    }
}

extension LocalFlowStateTests {
    @Test(arguments: ["class", "open class", "abstract class"])
    func finalOverrideNarrows(owner: String) throws {
        _ = try semaContext(from: """
        open class Base { open val value: String? = null }
        \(owner) Derived : Base() { final override val value: String? = "value" }
        fun length(item: Derived): Int {
            if (item.value != null) return item.value.length
            return 0
        }
        """, includeStdlib: false)
    }

    @Test
    func overrideInAbstractOwnerDoesNotNarrow() throws {
        _ = try semaContext(from: """
        open class Base { open val value: String? = null }
        abstract class Derived : Base() { override val value: String? = "value" }
        fun length(item: Derived): Int {
            if (item.value != null) return item.value.length
            return 0
        }
        """, expecting: [.error("KSWIFTK-SEMA-0026")], includeStdlib: false)
    }

    @Test(arguments: ["", "    get"])
    func packagePropertyUsesMemberCacheAndImportedPropertyIsRejected(getter: String) throws {
        let ctx = try semaContext(from: """
        package sample
        val value: String? = "value"
        \(getter)
        fun length(): Int {
            if (value != null) return value.length
            return 0
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(
            fqName: ["sample", "value"].map { ctx.interner.intern($0) }
        ))

        let analyzer = DataFlowAnalyzer()
        #expect(analyzer.isStableTopLevelProperty(property, ast: ast, sema: sema))
        #expect(analyzer.stableMemberProperties[property] == true)
        sema.symbols.insertFlags(.importedLibrary, for: property)
        #expect(analyzer.isStableMemberProperty(property, ast: ast, sema: sema))

        let freshAnalyzer = DataFlowAnalyzer()
        #expect(!freshAnalyzer.isStableTopLevelProperty(property, ast: ast, sema: sema))
        #expect(freshAnalyzer.stableMemberProperties[property] == false)
    }
}

@Suite
struct DeferredMutationLeanTests {
    @Test(arguments: [true, false])
    func onlyTheMappedCallsInPlaceParameterPreservesSmartCasts(writesInPlace: Bool) throws {
        let now = writesInPlace ? "{ value = 5 }" : "{}"
        let later = writesInPlace ? "{}" : "{ value = 5 }"
        _ = try semaContext(
            from: [
                """
                package kotlin.contracts
                enum class InvocationKind { UNKNOWN }
                interface CallsInPlace
                interface ContractBuilder {
                    fun <T> callsInPlace(lambda: () -> T, kind: InvocationKind): CallsInPlace
                }
                fun contract(builder: ContractBuilder.() -> Unit) {}
                """,
                """
                import kotlin.contracts.*

                fun schedule(now: () -> Unit, later: () -> Unit): () -> Unit {
                    contract { callsInPlace(now, InvocationKind.UNKNOWN) }
                    now()
                    return later
                }

                class Payload { fun touch() {} }
                fun probe() {
                    var value: Any = Payload()
                    val deferred = schedule(later = \(later), now = \(now))
                    if (value is Payload) value.touch()
                    deferred()
                }
                """
            ],
            expecting: writesInPlace ? [] : [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }

    @Test(arguments: [true, false])
    func distinguishesInlineParametersFromNoinlineParameters(allowsNonLocalReturn: Bool) throws {
        let modifier = allowsNonLocalReturn ? "" : "noinline "
        _ = try semaContext(
            from: """
            inline fun invoke(\(modifier)block: () -> Unit) { block() }
            class Payload { fun touch() {} }
            fun probe() {
                var value: Any = Payload()
                invoke { value = 5 }
                if (value is Payload) value.touch()
            }
            """,
            expecting: allowsNonLocalReturn ? [] : [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: false
        )
    }
}

#if canImport(Testing)
@Suite
struct CallsInPlacePromotionLeanTests {

    @Test
    func mapsNamedLambdasAndRequiresAnUnconditionalCall() throws {
        let contracts = """
        package kotlin.contracts
        enum class InvocationKind { EXACTLY_ONCE, AT_LEAST_ONCE, AT_MOST_ONCE }
        interface CallsInPlace
        interface ContractBuilder {
            fun <T> callsInPlace(lambda: () -> T, kind: InvocationKind): CallsInPlace
        }
        fun contract(builder: ContractBuilder.() -> Unit) {}
        """
        let source = """
        import kotlin.contracts.*

        fun String.invokeBlocks(first: () -> Unit, second: () -> Unit, maybe: () -> Unit) {
            contract {
                callsInPlace(first, InvocationKind.EXACTLY_ONCE)
                callsInPlace(second, InvocationKind.AT_LEAST_ONCE)
                callsInPlace(maybe, InvocationKind.AT_MOST_ONCE)
            }
            first()
            second()
            second()
        }

        fun unconditional(receiver: String): Int {
            var shared: Int
            var definite: Int
            var repeated: Int
            receiver.invokeBlocks(
                maybe = {},
                second = { shared = 2; repeated = 3 },
                first = { shared = 1; definite = 4 }
            )
            return shared + definite + repeated
        }

        fun safe(receiver: String?): Int {
            var conditional: Int
            receiver?.invokeBlocks(maybe = {}, second = {}, first = { conditional = 5 })
            return conditional
        }

        fun optional(receiver: String): Int {
            var skipped: Int
            receiver.invokeBlocks(maybe = { skipped = 6 }, second = {}, first = {})
            return skipped
        }
        """
        _ = try semaContext(
            from: [contracts, source],
            expecting: [
                .error("KSWIFTK-SEMA-0031", containing: "conditional"),
                .error("KSWIFTK-SEMA-0031", containing: "skipped"),
            ],
            includeStdlib: false
        )
    }
}
#endif

@Suite
struct InlineLambdaDefiniteAssignmentTests {
    @Test
    func testParameterizedInlineContractInitializesCapturedVariable() throws {
        let kinds = ["EXACTLY_ONCE", "AT_LEAST_ONCE", "AT_MOST_ONCE", "UNKNOWN", ""]
        let sources = kinds.enumerated().map { index, kind in
            """
            package parameterizedContract\(index)
            import kotlin.contracts.*
            @OptIn(ExperimentalContracts::class)
            inline fun readFromHead(head: Int, block: (Int) -> Int): Int {
                contract { callsInPlace(block\(kind.isEmpty ? "" : ", InvocationKind.\(kind)")) }
                return block(head)
            }
            fun read(block: (Int) -> Int): Int {
                var result: Int
                readFromHead(block = { array ->
                    result = block(array)
                    result
                }, head = 0)
                return result
            }
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(2) {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(errors.isEmpty, "\(path): \(errors)")
            }
            for path in paths.dropFirst(2) {
                assertHasDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }

    @Test
    func testParameterizedInlineCallRequiresGuaranteedAssignment() throws {
        let sources = [
            """
            package parameterizedNoContract
            inline fun readFromHead(block: (Int) -> Int): Int = block(0)
            fun read(block: (Int) -> Int): Int {
                var result: Int
                readFromHead { array -> result = block(array); result }
                return result
            }
            """,
            """
            package parameterizedConditionalAssignment
            import kotlin.contracts.*
            @OptIn(ExperimentalContracts::class)
            inline fun readFromHead(block: (Int) -> Int): Int {
                contract { callsInPlace(block, InvocationKind.EXACTLY_ONCE) }
                return block(0)
            }
            fun read(flag: Boolean): Int {
                var result: Int
                readFromHead { array ->
                    if (flag) result = array
                    array
                }
                return result
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                assertHasDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }

    @Test
    func testOnlyUnconditionalSingleInvocationInitializesCapturedVariable() throws {
        let sources = [
            """
            package inlineOnceExpression
            inline fun runIt(block: () -> Int): Int = block()
            fun g(block: () -> Int): Int {
                var result: Int
                runIt { result = block(); result }
                return result
            }
            """,
            """
            package inlineOnceBlock
            inline fun runIt(block: () -> Unit) { block() }
            fun g(): Int {
                var result: Int
                runIt { result = 42 }
                return result
            }
            """,
            """
            package inlineNever
            inline fun skip(block: () -> Unit) {}
            fun g(): Int {
                var result: Int
                skip { result = 42 }
                return result
            }
            """,
            """
            package inlineMaybe
            inline fun sometimes(flag: Boolean, block: () -> Unit) {
                if (flag) block()
            }
            fun g(): Int {
                var result: Int
                sometimes(false) { result = 42 }
                return result
            }
            """,
            """
            package ordinaryOnce
            fun runIt(block: () -> Unit) { block() }
            fun g(): Int {
                var result: Int
                runIt { result = 42 }
                return result
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(2) {
                assertNoDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
            for path in paths.dropFirst(2) {
                assertHasDiagnostic("KSWIFTK-SEMA-0031", in: diagnosticsForPath(path, in: ctx))
            }
        }
    }
}
