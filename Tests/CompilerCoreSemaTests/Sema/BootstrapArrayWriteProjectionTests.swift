@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BootstrapArrayWriteProjectionTests {
    @Test(arguments: [
        ("Array<out String>", "\"value\""),
        ("Array<out String?>", "null"),
        ("Array<*>", "\"value\""),
        ("Array<in String>", "7"),
    ])
    func rawArraySetterRejectsValuesOutsideItsWriteProjection(
        arrayType: String,
        value: String
    ) throws {
        let ctx = makeContextFromSource("""
        fun write(values: \(arrayType)) { values[0] = \(value) }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0473"])
    }

    @Test
    func validWritesAndLexicalOperatorKeepTheirUsualResolution() throws {
        let ctx = makeContextFromSource("""
        fun invariant(a: Array<String>) { a[0] = "value" }
        fun contravariant(a: Array<in String>) { a[0] = "value" }
        fun primitive(a: IntArray) { a[0] = 7 }
        fun bottom(a: Array<out String>, absent: Nothing) { a[0] = absent }
        operator fun Array<out String>.set(index: Long, value: String) {}
        fun lexical(a: Array<out String>) { a[0L] = "local operator" }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let target = try #require(ctx.symbol("set"))
        let hasLexicalBinding = firstExprID(in: ast) { id, expr in
            guard case .indexedAssign = expr else { return false }
            return sema.bindings.callBinding(for: id)?.chosenCallee == target
        } != nil
        #expect(hasLexicalBinding)
    }
}
