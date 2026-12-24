import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CollectionWindowedBindingTests {
    @Test(arguments: [false, true])
    func selectedWindowedKeepsTheKotlinCalleeAndCallback(typedCallback: Bool) throws {
        let call = typedCallback
            ? "values.windowed(2, 1, false, transform = transform)"
            : "values.windowed(2, 1, false) { 'a' }"
        let ctx = try kirContext(from: """
        package kotlin.collections

        fun Iterable<Int>.windowed(
            size: Int, step: Int, partialWindows: Boolean, transform: (List<Int>) -> Char
        ): List<Char>? = null

        fun check(values: Iterable<Int>, transform: (List<Int>) -> Char): List<Char>? = \(call)
        """, includeStdlib: false)
        let body = try findKIRFunctionBody(named: "check", in: try #require(ctx.kir), interner: ctx.interner)
        let symbols = try #require(ctx.sema).symbols
        let fqn = ["kotlin", "collections", "windowed"].map(ctx.interner.intern)
        #expect(body.contains { instruction in
            guard case let .call(symbol?, _, arguments, _, _, _, _, _) = instruction else { return false }
            return symbols.symbol(symbol)?.fqName == fqn && arguments.count == 5
        })
    }

    @Test(arguments: ["unbound", "source", "artifact"])
    func onlyUnboundWindowedTransformUsesItsThrowingBridge(origin: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let range = makeRange()
        let list = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "List"])
        let type = fixture.types.make(.classType(ClassType(classSymbol: list, args: [.invariant(fixture.types.intType)])))
        let receiver = appendTypedExpr(.intLiteral(0, range), type: type, fixture: fixture)
        let size = appendTypedExpr(.intLiteral(2, range), type: fixture.types.intType, fixture: fixture)
        let transform = appendTypedExpr(
            .callableRef(receiver: nil, member: fixture.interner.intern("transform"), range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        let loweredReceiver = fixture.kirArena.appendTemporary(type: type)
        let loweredSize = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let loweredTransform = fixture.kirArena.appendTemporary(type: fixture.types.anyType)
        let result = fixture.kirArena.appendTemporary(type: type)
        let chosen: SymbolID?
        if origin == "unbound" {
            chosen = nil
        } else {
            let fqn = ["kotlin", "collections", "windowed"].map(fixture.interner.intern)
            chosen = fixture.symbols.define(
                kind: .function, name: fqn[2], fqName: fqn,
                declSite: origin == "source" ? range : nil, visibility: .public,
                flags: origin == "artifact" ? [.importedLibrary] : []
            )
        }
        var instructions: [KIRInstruction] = []
        let lowered = fixture.driver.callLowerer.lowerLegacyListWindowChunkCall(
            receiverExpr: receiver, calleeNameStr: "windowed", args: [CallArgument(expr: size), CallArgument(expr: transform)],
            ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
            chosenCallee: chosen, loweredReceiverID: loweredReceiver, normalizedArgIDs: [loweredSize, loweredTransform],
            parameterMapping: [:], result: result, instructions: &instructions
        )
        if chosen != nil {
            #expect(lowered == nil)
            #expect(instructions.isEmpty)
            return
        }
        #expect(lowered == result)
        #expect(instructions.contains { instruction in
            guard case let .call(nil, callee, args, returned, true, thrown?, _, _) = instruction else { return false }
            return fixture.interner.resolve(callee) == "__kk_list_windowed_transform"
                && args.count == 6 && args.prefix(2).elementsEqual([loweredReceiver, loweredSize])
                && returned == result && fixture.kirArena.exprType(thrown) == fixture.types.nullableAnyType
        })
    }
}
