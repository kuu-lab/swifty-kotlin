@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OpenEndRangeEmptinessDeclarationTests {
    @Test
    func nominalInterfaceCannotInventMissingEmptiness() throws {
        let ctx = try semaContext(from: """
            package kotlin.ranges
            interface OpenEndRange<T>
            fun invalid(r: OpenEndRange<Int>): Boolean = r.isEmpty()
            fun invalidSafe(r: OpenEndRange<Int>?): Boolean? = r?.isEmpty()
            """, expecting: [.error(count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func declaredAndLexicalEmptinessRetainTheirSelectedReturnTypes() throws {
        for (declaration, owner) in [
            ("interface OpenEndRange<T> { fun isEmpty(): String }", ["kotlin", "ranges", "OpenEndRange", "isEmpty"]),
            ("interface OpenEndRange<T>\nfun OpenEndRange<Int>.isEmpty(): String = \"own\"", ["kotlin", "ranges", "isEmpty"]),
        ] {
            let ctx = try kirContext(from: """
                package kotlin.ranges
                \(declaration)
                fun valid(r: OpenEndRange<Int>): String = r.isEmpty()
                fun safe(r: OpenEndRange<Int>?): String? = r?.isEmpty()
                """, includeStdlib: false, allowDefaultStdlibLibrary: false)
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let chosen = try #require(sema.symbols.lookup(fqName: owner.map(ctx.interner.intern)))
            var calls = 0
            for (index, expr) in ast.arena.exprs.enumerated() {
                let safe: Bool
                switch expr {
                case let .memberCall(_, name, _, _, _) where name == ctx.interner.intern("isEmpty"):
                    safe = false
                case let .safeMemberCall(_, name, _, _, _) where name == ctx.interner.intern("isEmpty"):
                    safe = true
                default: continue
                }
                let id = ExprID(rawValue: Int32(index))
                #expect(sema.bindings.callBinding(for: id)?.chosenCallee == chosen)
                #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
                calls += 1
            }
            #expect(calls == 2)
            try LoweringPhase().run(ctx)
            #expect(!ctx.diagnostics.hasError)
        }
    }

    @Test
    func sourceFreeFloatingMarkersRetainTheirEmptinessBridge() throws {
        let ctx = try kirContext(from: """
            fun closed(): Boolean = (1.0..2.0).isEmpty()
            fun open(): Boolean = (2.0..<1.0).isEmpty()
            fun openFloat(): Boolean = (2f..<1f).isEmpty()
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expr,
                  name == ctx.interner.intern("isEmpty")
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 3)
        #expect(calls.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.booleanType })
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}
