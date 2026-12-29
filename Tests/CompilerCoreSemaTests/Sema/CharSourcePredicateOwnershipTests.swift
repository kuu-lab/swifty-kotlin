@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharSourcePredicateOwnershipTests {
    @Test(arguments: ["isISOControl", "isJavaIdentifierPart", "isJavaIdentifierStart"])
    func noStdlibDoesNotInventLibraryPredicates(name: String) throws {
        let ctx = makeContextFromSource("fun classify(c: Char): Boolean = c.\(name)()")
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "text", name].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)

        let nullableResult = try #require(sema.symbols.lookupAll(
            fqName: ["kotlin", "text", "toIntOrNull"].map(ctx.interner.intern)
        ).first { id in
            sema.symbols.functionSignature(for: id)?.receiverType == sema.types.charType
        })
        let nullableSignature = try #require(sema.symbols.functionSignature(for: nullableResult))
        #expect(nullableSignature.returnType == sema.types.makeNullable(sema.types.intType))

        let category = try #require(sema.symbols.lookupNominal(
            fqName: ["kotlin", "text", "CharCategory"].map(ctx.interner.intern)
        ))
        let categoryMember = try #require(sema.symbols.lookupAll(
            fqName: ["kotlin", "text", "category"].map(ctx.interner.intern)
        ).first { id in
            sema.symbols.functionSignature(for: id)?.receiverType == sema.types.charType
        })
        let categorySignature = try #require(sema.symbols.functionSignature(for: categoryMember))
        #expect(sema.types.kind(of: categorySignature.returnType) == .classType(ClassType(
            classSymbol: category, args: [], nullability: .nonNull
        )))
    }
}
