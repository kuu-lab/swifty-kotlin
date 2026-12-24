import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CollectionChunkedBindingTests {
    @Test
    func selectedChunkedTransformUsesTheKotlinDeclaration() throws {
        let ctx = try kirContext(
            from: """
            package kotlin.collections
            fun Iterable<Int>.chunked(size: Int, transform: (List<Int>) -> Char): List<Char>? = null
            fun chunkedTransform(values: List<Int>, fallback: Char): List<Char>? =
                values.chunked(2) { fallback }
            """,
            includeStdlib: false
        )
        let body = try findKIRFunctionBody(named: "chunkedTransform", in: try #require(ctx.kir), interner: ctx.interner)
        let symbols = try #require(ctx.sema).symbols
        let expectedFQName = ["kotlin", "collections", "chunked"].map(ctx.interner.intern)
        #expect(body.contains { instruction in
            guard case let .call(symbol?, _, _, _, _, _, _, _) = instruction else { return false }
            return symbols.symbol(symbol)?.fqName == expectedFQName
        })
    }

    @Test
    func unboundChunkedTransformRetainsItsThrowingBridge() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let listSymbol = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "List"])
        let listType = fixture.types.make(
            .classType(ClassType(classSymbol: listSymbol, args: [.invariant(fixture.types.intType)], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: listType, fixture: fixture)
        let size = appendTypedExpr(.intLiteral(2, range), type: fixture.types.intType, fixture: fixture)
        let transform = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("transform"), range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        let loweredReceiver = fixture.kirArena.appendTemporary(type: listType)
        let loweredSize = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let loweredTransform = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let result = fixture.kirArena.appendTemporary(type: listType)
        var instructions: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerLegacyListWindowChunkCall(
            receiverExpr: receiver, calleeNameStr: "chunked", args: [CallArgument(expr: size), CallArgument(expr: transform)],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            chosenCallee: nil, loweredReceiverID: loweredReceiver, normalizedArgIDs: [loweredSize, loweredTransform],
            parameterMapping: [:], result: result, instructions: &instructions
        )
        #expect(lowered == result)
        #expect(instructions.contains { instruction in
            guard case let .call(nil, callee, args, returned, true, thrown?, _, _) = instruction else { return false }
            return fixture.interner.resolve(callee) == "__kk_list_chunked_transform"
                && args.count == 4 && args.prefix(2).elementsEqual([loweredReceiver, loweredSize])
                && returned == result && fixture.kirArena.exprType(thrown) == fixture.types.nullableAnyType
        })
    }
}
