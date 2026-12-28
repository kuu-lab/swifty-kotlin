@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct LiteralAwareMemberFallbackTests {
    @Test(arguments: ["Byte", "UByte"])
    func namedNarrowLiteralBindsTheDeclaredMember(type: String) throws {
        let literal = type == "Byte" ? "-128" : "255u"
        let ctx = try semaContext(from: """
        class Buf { fun write(value: \(type)) {} }
        fun f(buf: Buf) { buf.write(value = \(literal)) }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "write"
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["Buf", "write"])
        #expect(signature.parameterTypes == [type == "Byte" ? sema.types.byteType : sema.types.ubyteType])
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test(arguments: ["Byte", "UByte"])
    func definitelyNullReceiverRetainsUnsafeDiagnosticForNarrowLiteral(type: String) throws {
        let literal = type == "Byte" ? "-128" : "255u"
        let ctx = makeContextFromSource("""
        class Buf { fun write(value: \(type)) {} }
        fun f() {
            var buf: Buf? = null
            buf = Buf()
            buf = null
            buf.write(value = \(literal))
        }
        """, includeStdlib: false)
        try runSema(ctx)
        let diagnostic = try #require(ctx.diagnostics.diagnostics.first { $0.code == "KSWIFTK-SEMA-0026" })
        #expect(diagnostic.message == "Only safe (?.) or non-null asserted (!!.) calls are allowed on a nullable receiver.")
        #expect(!ctx.diagnostics.diagnostics.contains {
            ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0024"].contains($0.code)
        })
    }
}
