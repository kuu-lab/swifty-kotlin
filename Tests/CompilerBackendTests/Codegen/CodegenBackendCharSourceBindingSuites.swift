#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCharExecutionTests {

    @Test
    func testCharISOControlBindsBundledKotlin() throws {
        let ctx = try semaContext(
            from: "fun classify(c: Char): Boolean = c.isISOControl()",
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFiles = Set(ctx.options.inputs)
        let call = try #require(ast.arena.exprs.indices.first { index in
            guard case let .memberCall(_, name, _, _, range) = ast.arena.exprs[index],
                  userFiles.contains(ctx.sourceManager.path(of: range.start.file))
            else { return false }
            return ctx.interner.resolve(name) == "isISOControl"
        })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }
}

@Suite
struct CodegenBackendCharJavaIdentifierPartTests {
    @Test
    func testCharJavaIdentifierPartBindsBundledKotlin() throws {
        let ctx = try semaContext(
            from: "fun classify(c: Char): Boolean = c.isJavaIdentifierPart()",
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFiles = Set(ctx.options.inputs)
        let call = try #require(ast.arena.exprs.indices.first { index in
            guard case let .memberCall(_, name, _, _, range) = ast.arena.exprs[index],
                  userFiles.contains(ctx.sourceManager.path(of: range.start.file))
            else { return false }
            return ctx.interner.resolve(name) == "isJavaIdentifierPart"
        })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }
}

@Suite
struct CodegenBackendCharPredicatesTests {

    @Test
    func testCharJavaIdentifierStartBindsBundledKotlin() throws {
        let ctx = try semaContext(
            from: "fun classify(c: Char): Boolean = c.isJavaIdentifierStart()",
            includeStdlib: true
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let userFiles = Set(ctx.options.inputs)
        let call = try #require(ast.arena.exprs.indices.first { index in
            guard case let .memberCall(_, name, _, _, range) = ast.arena.exprs[index],
                  userFiles.contains(ctx.sourceManager.path(of: range.start.file))
            else { return false }
            return ctx.interner.resolve(name) == "isJavaIdentifierStart"
        })
        let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(call))))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
    }
}
#endif
