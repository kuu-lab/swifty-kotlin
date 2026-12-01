#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension OverloadResolverTests {
    @Test func testNaturalMatchKeepsSelectedSymbolAndInferredType() throws {
        let ctx = try semaContext(
            from: """
            fun <T> identity(value: T): T = value
            fun show(value: Long): Long = value
            fun show(value: Int): Int = value
            fun show(value: Any?): Any? = value
            fun use() = show(identity(5))
            """,
            includeStdlib: false
        )
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let show = try #require(nameRefCallExprID(named: "show", in: ast, interner: ctx.interner))
        let identity = try #require(nameRefCallExprID(named: "identity", in: ast, interner: ctx.interner))
        let selected = try #require(sema.bindings.callBinding(for: show)?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: selected)?.parameterTypes == [sema.types.intType])
        #expect(sema.bindings.exprType(for: show) == sema.types.intType)
        #expect(sema.bindings.callBinding(for: identity)?.substitutedTypeArguments == [sema.types.intType])
    }

    @Test func testEquivalentMembersPreferRealDeclarationAndPreserveImportedAmbiguity() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        types.symbolTable = symbols
        let name = interner.intern("choose")
        let callRange = makeRange(start: 100, end: 109)
        let syntheticRange = makeRange(start: 10, end: 15)
        let firstRange = makeRange(start: 20, end: 25)
        let secondRange = makeRange(start: 30, end: 35)

        func defineMember(_ ownerName: String, site: SourceRange, flags: SymbolFlags = []) -> SymbolID {
            let owner = interner.intern(ownerName)
            let ownerSymbol = symbols.define(kind: .object, name: owner, fqName: [owner], declSite: nil, visibility: .public)
            let member = symbols.define(
                kind: .function, name: name, fqName: [owner, name], declSite: site, visibility: .public, flags: flags
            )
            symbols.setParentSymbol(ownerSymbol, for: member)
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [types.intType], returnType: types.stringType),
                for: member
            )
            return member
        }

        let synthetic = defineMember("Synthetic", site: syntheticRange, flags: .synthetic)
        let first = defineMember("First", site: firstRange)
        let second = defineMember("Second", site: secondRange)
        let candidates = [second, synthetic, first]
        let args = [CallArg(type: types.intType)]

        let inherited = resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(range: callRange, calleeName: name, args: args),
            expectedType: nil,
            ctx: ctx
        )
        #expect(inherited.chosenCallee == first)
        #expect(inherited.chosenCallee.flatMap { symbols.functionSignature(for: $0)?.returnType } == types.stringType)
        #expect(inherited.parameterMapping == [0: 0])
        #expect(inherited.diagnostic == nil)

        let imported = resolver.resolveCall(
            candidates: candidates,
            call: CallExpr(
                range: callRange, calleeName: name, args: args, boundObjectDispatchReceiverCandidates: [first, second]
            ),
            expectedType: nil,
            ctx: ctx
        )
        #expect(imported.chosenCallee == nil)
        #expect(imported.diagnostic?.code == "KSWIFTK-SEMA-0003")
        #expect(imported.diagnostic?.primaryRange == callRange)
        #expect(imported.diagnostic?.secondaryRanges == [syntheticRange, firstRange, secondRange])
    }
}
#endif
