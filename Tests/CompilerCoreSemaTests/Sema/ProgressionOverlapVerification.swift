@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ProgressionOverlapVerification {
    @Test func progressionMembersResolve() throws {
        let ctx = try semaContext(from: """
        fun pInt(p: IntProgression) { p.first; p.last; p.first(); p.last(); p.firstOrNull(); p.lastOrNull() }
        fun pLong(p: LongProgression) { p.first; p.last; p.first(); p.last(); p.firstOrNull(); p.lastOrNull() }
        fun pChar(p: CharProgression) { p.first; p.last; p.first(); p.last(); p.firstOrNull(); p.lastOrNull() }
        fun pUInt(p: UIntProgression) { p.first; p.last; p.first(); p.last(); p.firstOrNull(); p.lastOrNull() }
        fun pULong(p: ULongProgression) { p.first; p.last; p.first(); p.last(); p.firstOrNull(); p.lastOrNull() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let warnings = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("Progression") }
        #expect(warnings.isEmpty, "\(warnings)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["first", "last", "firstOrNull", "lastOrNull"])
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, String)? in
            guard case let .memberCall(_, name, _, args, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  args.isEmpty, names.contains(ctx.interner.resolve(name))
            else { return nil }
            return (ExprID(rawValue: Int32(index)), ctx.interner.resolve(name))
        }
        let (functionCalls, propertyReads) = (
            calls.filter { ast.arena.isExplicitCall($0.0) },
            calls.filter { !ast.arena.isExplicitCall($0.0) }
        )
        try #require(functionCalls.count == 20)
        try #require(propertyReads.count == 10)
        for (id, name) in propertyReads {
            let property = try #require(sema.bindings.identifierSymbol(for: id), "\(name)")
            #expect(sema.symbols.symbol(property)?.kind == .property)
            #expect(sema.symbols.isSourceBackedSymbol(property), "\(name)")
        }
        for (id, name) in functionCalls {
            let callee = try #require(sema.bindings.callBinding(for: id)?.chosenCallee, "\(name)")
            let file = sema.symbols.sourceFileID(for: callee).map { ctx.sourceManager.path(of: $0) }
            #expect(sema.symbols.isSourceBackedSymbol(callee), "\(name)")
            #expect(sema.symbols.symbol(callee)?.kind == .function)
            #expect(file?.hasPrefix("__bundled_kotlin/ranges/") == true, "\(name): \(file ?? "nil")")
        }
    }
}
