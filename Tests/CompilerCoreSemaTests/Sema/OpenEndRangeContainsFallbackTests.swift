@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OpenEndRangeContainsFallbackTests {
    private static let openRangeDeclaration = """
    package kotlin.ranges

    public interface OpenEndRange<T> {
        public val start: T
        public val endExclusive: T
        public operator fun contains(value: T): Boolean
    }
    """

    @Test
    func doesNotResolveMisspelledMemberAsContains() throws {
        let ctx = try semaContext(from: [Self.openRangeDeclaration, """
        package rangeprobe

        fun OpenEndRange<Int>.contains(value: Long): Boolean = value == 2L
        fun check(range: OpenEndRange<Int>, value: Long): Boolean = range.contians(value)
        """], expecting: [.anySeverity("KSWIFTK-SEMA-0024")])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("contians")
        })
        let typoName = ctx.interner.intern("contians")
        let call = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] { return name == typoName }
            return false
        })
        #expect(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))) == nil)
    }

    @Test
    func retainsScopedCrossWidthExtension() throws {
        let ctx = try semaContext(from: [Self.openRangeDeclaration, """
        package rangeprobe

        fun OpenEndRange<Int>.contains(value: Long): Boolean = value == 2L
        fun check(range: OpenEndRange<Int>, value: Long): Boolean = range.contains(value)
        """])
        let sema = try #require(ctx.sema)
        let fqName = ["rangeprobe", "contains"].map(ctx.interner.intern)
        let chosen = try #require(sema.symbols.lookup(fqName: fqName))
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        #expect(signature.parameterTypes == [sema.types.longType])
        #expect(signature.returnType == sema.types.booleanType)
        #expect(sema.bindings.callBindings.values.contains {
            $0.chosenCallee == chosen && $0.parameterMapping == [0: 0]
        })
    }
}
