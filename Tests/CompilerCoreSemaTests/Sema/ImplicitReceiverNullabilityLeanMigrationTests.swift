@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitReceiverNullabilityLeanMigrationTests {
    private func expectAccepted(_ source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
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
        try expectUnsafeRejection("""
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String.firstCode(): Int = 1
        fun viaNullable(s: String?): Int = scopeOf(s) { firstCode() }
        """)
    }

    @Test
    func nullableReceiverStillResolvesCompatibleExtensions() throws {
        try expectAccepted("""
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
        try expectAccepted("""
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
        try expectAccepted("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun <T : Any> T.nonNullExt(): Int = 1
        fun viaNonNull(b: Box): Int = scopeOf(b) { nonNullExt() }
        """)
    }

    @Test
    func anyMemberArityExceptionKeepsZeroArgumentHashCodeSafe() throws {
        try expectAccepted("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun Box.hashCode(): Int = 7
        fun viaNullable(b: Box?): Int = scopeOf(b) { hashCode() }
        """)
    }

    @Test
    func anyMemberArityExceptionKeepsOneArgumentEqualsSafe() throws {
        try expectAccepted("""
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
        try expectAccepted("""
        class Box
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun Box.toString(extra: Int): String = "x"
        fun viaNonNull(b: Box): String = scopeOf(b) { toString(1) }
        """)
    }

    @Test
    func compatibilityOracleChainPreservesLazyOrder() {
        var facts = LeanImplicitReceiverCompatFacts()
        facts.callSiteNullability = .nonNull
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .initial) == .compatible)

        facts.callSiteNullability = .platformType
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .initial) == .compatible)

        facts.callSiteNullability = .nullable
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .initial) == .needSubtype)

        facts.subtypeMatch = true
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .subtype) == .compatible)

        facts.subtypeMatch = false
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .subtype) == .needTypeParamShape)
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .typeParamShape) == .incompatible)

        facts.declaredIsTypeParam = true
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .typeParamShape) == .needBoundNullability)

        facts.boundsExhausted = true
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .bounds) == .compatible)

        facts.boundsExhausted = false
        facts.boundNullability = .nonNull
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .bounds) == .incompatible)

        facts.boundNullability = .nullable
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .bounds) == .needBoundNullability)

        facts.boundNullability = .platformType
        #expect(LeanParser.implicitReceiverCompatAction(facts: facts, stage: .bounds) == .needBoundNullability)
    }

    @Test
    func unsafeCallOracleChainKeepsAnyMemberArityExceptions() {
        var facts = LeanUnsafeImplicitReceiverCallFacts()
        facts.supplyingNullability = .nonNull
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .initial) == .safe)

        facts.supplyingNullability = .nullable
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .initial) == .needSignature)

        facts.hasSignature = true
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterSignature) == .safe)

        facts.hasDeclaredReceiver = true
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterSignature) == .needCompatibility)

        facts.compatible = true
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .safe)

        facts.compatible = false
        facts.isMemberExtension = true
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .unsafeCall)

        facts.isMemberExtension = false
        facts.hasName = false
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .unsafeCall)

        facts.hasName = true
        facts.nameClass = .toString
        facts.argCount = 0
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .safe)

        facts.argCount = 1
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .unsafeCall)

        facts.nameClass = .hashCode
        facts.argCount = 0
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .safe)

        facts.nameClass = .equals
        facts.argCount = 1
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .safe)

        facts.argCount = 0
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .unsafeCall)

        facts.argCount = 2
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .unsafeCall)

        facts.nameClass = .other
        facts.argCount = 0
        #expect(LeanParser.unsafeImplicitReceiverCallAction(facts: facts, stage: .afterCompat) == .unsafeCall)
    }
}
