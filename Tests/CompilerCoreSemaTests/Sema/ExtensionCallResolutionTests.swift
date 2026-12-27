@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ExtensionCallResolutionTests {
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

#if canImport(Testing)
    @Test("User extension shadows its bundled-source twin through Sema and the Lean filter")
    func userSourceShadowsBundledSourceTwin() throws {
        let bundledSource = """
        package sample.library

        class Receiver
        fun Receiver.choose() {}
        """
        let userSource = """
        package sample.library

        fun Receiver.choose() {}

        class Probe {
            fun run(receiver: Receiver) {
                receiver.choose()
            }
        }
        """
        try withTemporaryFile(contents: userSource) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_sample_library.kt",
                contents: Data(bundledSource.utf8),
                origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            var chosen: [SemanticSymbol] = []
            for index in ast.arena.exprs.indices {
                let call = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, calleeName, _, _, _) = ast.arena.expr(call),
                      ctx.interner.resolve(calleeName) == "choose",
                      let callee = sema.bindings.callBinding(for: call)?.chosenCallee,
                      let symbol = sema.symbols.symbol(callee)
                else { continue }
                chosen.append(symbol)
            }
            #expect(chosen.count == 1)
            #expect(
                chosen.first.map { $0.fqName.map { ctx.interner.resolve($0) } }
                    == ["sample", "library", "choose"],
                "choose resolved to \(chosen.first?.fqName ?? [])"
            )
            let file = try #require(chosen.first?.declSite?.start.file)
            #expect(ctx.sourceManager.origin(of: file) == .user)
        }
    }
#endif

    private func expectAcceptedImplicitReceiver(_ source: String) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
    }

    private func expectUnsafeRejection(_ source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" },
            "expected the unsafe nullable implicit-receiver call to be rejected: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func nullableReceiverRejectsNonNullExtension() throws {
        let ctx = makeContextFromSource("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String.firstCode(): Int = 1
        fun viaNullable(s: String?): Int = scopeOf(s) { firstCode() }
        """, includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains {
            $0.code == "KSWIFTK-SEMA-0026"
                && $0.message == "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver."
        })
    }

    @Test
    func nullableReceiverStillResolvesCompatibleExtensions() throws {
        try expectAcceptedImplicitReceiver("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String.firstCode(): Int = 1
        fun String?.safeCode(): Int = 2
        fun viaNullableExt(): Int = scopeOf(null as String?) { safeCode() }
        fun viaNonNull(): Int = scopeOf("ab") { firstCode() }
        fun String.outer(): Int = scopeOf(null as String?) { firstCode() }
        """)
    }

    @Test
    func unboundedTypeParameterExtensionAcceptsNullableReceiver() throws {
        try expectAcceptedImplicitReceiver("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun <T> T.plainExt(): Int = 1
        fun viaNullable(s: String?): Int = scopeOf(s) { plainExt() }
        """)
    }

    @Test
    func nonNullBoundedTypeParameterExtensionRejectsNullableReceiver() throws {
        try expectUnsafeRejection("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun <T : Any> T.nonNullExt(): Int = 1
        fun viaNullable(b: Box?): Int = scopeOf(b) { nonNullExt() }
        """)
    }

    @Test
    func nonNullBoundedTypeParameterExtensionAcceptsNonNullReceiver() throws {
        try expectAcceptedImplicitReceiver("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun <T : Any> T.nonNullExt(): Int = 1
        fun viaNonNull(b: Box): Int = scopeOf(b) { nonNullExt() }
        """)
    }

    @Test
    func anyMemberArityExceptionKeepsZeroArgumentHashCodeSafe() throws {
        try expectAcceptedImplicitReceiver("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun Box.hashCode(): Int = 7
        fun viaNullable(b: Box?): Int = scopeOf(b) { hashCode() }
        """)
    }

    @Test
    func anyMemberArityExceptionKeepsOneArgumentEqualsSafe() throws {
        try expectAcceptedImplicitReceiver("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun Box.equals(other: Box): Boolean = true
        fun viaNullable(b: Box?): Boolean = scopeOf(b) { equals(Box()) }
        """)
    }

    @Test
    func wrongArityToStringExtensionIsUnsafeOnNullableReceiver() throws {
        try expectUnsafeRejection("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun Box.toString(extra: Int): String = "x"
        fun viaNullable(b: Box?): String = scopeOf(b) { toString(1) }
        """)
    }

    @Test
    func wrongArityToStringExtensionIsSafeOnNonNullReceiver() throws {
        try expectAcceptedImplicitReceiver("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun Box.toString(extra: Int): String = "x"
        fun viaNonNull(b: Box): String = scopeOf(b) { toString(1) }
        """)
    }
}
