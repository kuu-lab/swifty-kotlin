@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite(.serialized)
struct IntegerCompanionConstantTests {
    @Test(arguments: ["Int", "Long"])
    func artifactConstantsUseTheCorrectCompanionAndInferTheirTypes(_ primitive: String) throws {
        let names = ["MAX_VALUE", "MIN_VALUE", "SIZE_BITS", "SIZE_BYTES"]
        let declarations = names.enumerated().flatMap { index, name in
            ["val direct\(index) = \(primitive).\(name)",
             "val receiver\(index) = \(primitive).Companion.\(name)"]
        }
        let printing = primitive == "Int"
            ? names.indices.flatMap { ["println(direct\($0))", "println(receiver\($0))"] } : []
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(
            from: "package golden.sema\nfun probe() {\n\((declarations + printing).joined(separator: "\n"))\n}",
            includeStdlib: true,
            stdlibLibraryPath: artifact
        )
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let companion = try #require(ctx.symbol("kotlin.\(primitive).Companion"))

        for name in names {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == 2)
            let expectedType = primitive == "Long" && !name.hasPrefix("SIZE_")
                ? sema.types.longType : sema.types.intType
            let callees = try calls.map { id in
                #expect(sema.bindings.exprType(for: id) == expectedType)
                return try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            }
            #expect(callees[0] == callees[1])
            let getter = try #require(sema.symbols.symbol(callees[0]))
            let signature = try #require(sema.symbols.functionSignature(for: callees[0]))
            let receiver = try #require(signature.receiverType)
            #expect(getter.fqName.dropLast().map(ctx.interner.resolve) == ["kotlin", name])
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected \(primitive).Companion receiver for \(name)")
                continue
            }
            #expect(owner.classSymbol == companion)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == expectedType)
        }
        var printedLocals = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(callee, _, arguments, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "println"
            else { continue }
            let argument = try #require(arguments.first)
            let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            let declaration = try #require(sema.symbols.symbol(target))
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "io", "println"])
            #expect(signature.parameterTypes == [sema.types.intType])
            #expect(signature.returnType == sema.types.unitType)
            #expect(sema.bindings.exprType(for: argument.expr) == sema.types.intType)
            printedLocals += 1
        }
        #expect(printedLocals == printing.count)
    }
}
