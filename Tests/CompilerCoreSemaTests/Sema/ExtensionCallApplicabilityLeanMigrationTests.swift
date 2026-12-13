@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ExtensionCallApplicabilityLeanMigrationTests {
    private func runSemaOn(_ source: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        return ctx
    }

    private func expectAccepted(_ source: String) throws {
        let ctx = try runSemaOn(source)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func expectRejected(_ source: String) throws {
        let ctx = try runSemaOn(source)
        #expect(
            ctx.diagnostics.diagnostics.contains {
                ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0480", "KSWIFTK-TYPE-0001"]
                    .contains($0.code)
            },
            "expected the extension call to be inapplicable: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func explicitTypeArgumentReceiverSubstitutionAndNamedMappingAreAccepted() throws {
        try expectAccepted("""
        class Box<T>(val value: T)
        fun <T> Box<T>.consume(value: T): T = value
        fun <T> Box<T>.consumePair(first: T, second: T): T = first
        fun constructed() = Box<Int>(1)
        fun use() {
            Box(1).consume<Int>(2)
            Box(1).consumePair(second = 2, first = 3)
        }
        """)
    }

    @Test
    func receiverSubstitutionRejectsIncompatibleExplicitTypeArgument() throws {
        try expectRejected("""
        class Box<T>(val value: T)
        fun <T> Box<T>.consume(value: T): T = value
        fun use() {
            Box(1).consume<String>("x")
        }
        """)
    }

    @Test
    func excessiveExplicitTypeArgumentsAreRejected() throws {
        try expectRejected("""
        class Box<T>(val value: T)
        fun <T> Box<T>.consume(value: T): T = value
        fun use() {
            Box(1).consume<Int, String>(2)
        }
        """)
    }

    @Test
    func constructorExplicitTypeArgumentsUseTheClassTypeParameterCount() throws {
        try expectAccepted("""
        class Box<T>(val value: T)
        fun use() = Box<Int>(1)
        """)
        try expectRejected("""
        class Box<T>(val value: T)
        fun use() = Box<Int, String>(1)
        """)
    }

    @Test
    func missingMappedArgumentIsRejected() throws {
        try expectRejected("""
        class Box<T>(val value: T)
        fun <T> Box<T>.consumePair(first: T, second: T): T = first
        fun use() {
            Box(1).consumePair(first = 2)
        }
        """)
    }

    @Test
    func lambdaFunctionAndSAMShapesAreAccepted() throws {
        try expectAccepted("""
        fun interface IntAction { fun run(value: Int): Int }
        fun String.perform(action: IntAction): Int = action.run(1)
        fun String.listen(block: (String) -> Int): Int = block(this)
        fun use() {
            "x".perform { value -> value }
            "x".listen { 1 }
        }
        """)
    }

    @Test
    func mismatchedLambdaAndSAMArityAreRejected() throws {
        try expectRejected("""
        fun interface IntAction { fun run(value: Int): Int }
        fun String.perform(action: IntAction): Int = action.run(1)
        fun use() {
            "x".perform { first, second -> first }
        }
        """)
    }

    @Test
    func callableReferenceArgumentIsAccepted() throws {
        try expectAccepted("""
        fun zero(): Int = 0
        fun String.listen(block: () -> Int): Int = block()
        fun use() = "x".listen(::zero)
        """)
    }

    @Test
    func functionValueCanUseSAMConversion() throws {
        try expectAccepted("""
        fun interface Action { fun run(): Int }
        fun String.perform(action: Action): Int = action.run()
        fun use() {
            val block: () -> Int = { 1 }
            "x".perform(block)
        }
        """)
    }

    @Test
    func spreadVarargIsAcceptedAndUnspreadArrayIsRejected() throws {
        try expectAccepted("""
        fun String.collect(vararg values: Int): Int = values.size
        fun use(xs: IntArray) = "x".collect(*xs)
        """)
        try expectRejected("""
        fun String.collect(vararg values: Int): Int = values.size
        fun use(xs: IntArray) = "x".collect(xs)
        """)
    }

    @Test
    func fittingIntegerLiteralIsAcceptedAndOutOfRangeLiteralIsRejected() throws {
        try expectAccepted("""
        fun String.small(value: Byte): Byte = value
        fun use() = "x".small(1)
        """)
        try expectRejected("""
        fun String.small(value: Byte): Byte = value
        fun use() = "x".small(128)
        """)
    }

    @Test
    func subtypeArgumentIsAcceptedAndUnrelatedArgumentIsRejected() throws {
        try expectAccepted("""
        open class Base
        class Child : Base()
        fun String.accept(value: Base): Base = value
        fun use() = "x".accept(Child())
        """)
        try expectRejected("""
        open class Base
        class Child : Base()
        fun String.accept(value: Base): Base = value
        fun use() = "x".accept("x")
        """)
    }
}
