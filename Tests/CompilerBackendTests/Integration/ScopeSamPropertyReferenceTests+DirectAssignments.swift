@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ScopeSamPropertyReferenceTests {
    @Test(arguments: [false, true], ["bound", "unbound", "local", "nominal", "function", "wrong", "nested"])
    func directReferencesDoNotAcquireSamWrappers(imported: Bool, mode: String) throws {
        let body = switch mode {
        case "unbound": "fun ref(): Reader = V::item"
        case "local": "fun ref(v: V) { val s: Supplier = v::item }"
        case "nominal": "fun ref(v: V): Supplier = v::n"
        case "function": "fun number(): Int = 7\nfun ref(): Supplier = ::number"
        case "wrong": "fun number(): String = \"wrong\"\nfun ref(): Supplier = ::number"
        case "nested": "fun take(s: Supplier) = s.get()\nfun ref(v: V) = take { val s: Supplier = v::item; s.get() }"
        default: "fun ref(v: V): Supplier = v::item"
        }
        let ctx = try propertyReferenceContext(imported: imported, source: """
            fun interface Supplier { fun get(): Int }
            fun interface Reader { fun get(v: V): Int }
            \(body)
            """, nearProperty: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let reference = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        })
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let expected = mode == "local" || mode == "nested" ? "KSWIFTK-SEMA-0468" : "KSWIFTK-SEMA-0469"
        let codes = mode == "wrong" ? ["KSWIFTK-TYPE-0001", expected] : [expected]
        #expect(errors.map(\.code) == codes, "\(errors)")
        #expect(!sema.bindings.isSamConversion(reference))
        #expect(sema.bindings.samInterfaceType(for: reference) == nil)
        #expect(sema.bindings.samUnderlyingFunctionType(for: reference) == nil)
    }

    @Test(arguments: [false, true])
    func samLiteralsAndCallableReferenceArgumentsRemainLegal(imported: Bool) throws {
        let ctx = try propertyReferenceContext(imported: imported, source: """
            fun interface Supplier { fun get(): Int }
            fun take(s: Supplier): Int = s.get()
            class C { fun member(s: Supplier): Int = s.get() }
            fun C.extension(s: Supplier): Int = s.get()
            fun literal(): Supplier = { 7 }
            fun structural(v: V): () -> Int = v::item
            fun explicit(v: V): Supplier = Supplier(v::item)
            fun scope(v: V): Int = take(v::item)
            fun member(c: C, v: V): Int = c.member(v::item)
            fun extension(c: C, v: V): Int = c.extension(v::item)
            """, nearProperty: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let references = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            if case .callableRef = ast.arena.expr($0) { return true }
            return false
        }
        #expect(references.count == 5)
        #expect(references.allSatisfy { sema.bindings.identifierSymbol(for: $0) == ctx.symbol("lib.item") })
        let adapted = references.filter { sema.bindings.isSamConversion($0) }
        #expect(adapted.count == 4)
        for reference in adapted {
            #expect(sema.bindings.samInterfaceType(for: reference) != nil)
            #expect(sema.bindings.samUnderlyingFunctionType(for: reference) != nil)
        }
    }
}
