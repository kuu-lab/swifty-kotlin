import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequencePredicateSentinelTests {
    @Test(arguments: ["any", "none"])
    func noPredicateFallbackUsesOneUntypedZeroForBothSlots(_ member: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let name = fixture.interner.intern(member)
        let sequence = defineSemanticSymbol(
            in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"]
        )
        let sequenceType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence,
            args: [.invariant(fixture.types.intType)],
            nullability: .nullable
        )))
        let loweredReceiver = fixture.kirArena.appendTemporary(type: sequenceType)
        let range = makeRange()
        let receiver = appendTypedExpr(.intLiteral(0, range), type: sequenceType, fixture: fixture)
        let markedIterable = appendTypedExpr(.intLiteral(0, range), type: fixture.types.anyType, fixture: fixture)
        let unrelated = appendTypedExpr(.intLiteral(0, range), type: fixture.types.intType, fixture: fixture)
        fixture.bindings.markCollectionExpr(markedIterable)
        let tentative = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["synthetic", member])
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: sequenceType, parameterTypes: [], returnType: fixture.types.booleanType),
            for: tentative
        )

        func lower(_ receiver: ExprID, recovered: Bool = false) -> (KIRExprID, [KIRInstruction]) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
                type: fixture.types.booleanType, fixture: fixture
            )
            if recovered { fixture.bindings.bindCallableTarget(expr, target: .symbol(tentative)) }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: name, args: [],
                ast: fixture.ast, sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            return (result, instructions)
        }

        let runtimeName = "kk_sequence_" + member
        for (result, code) in [lower(receiver), lower(markedIterable), lower(receiver, recovered: true)] {
            try #require(code.count == 2)
            guard case let .constValue(zero, .intLiteral(0)) = code[0],
                  case let .call(symbol, callee, arguments, returned, canThrow, thrown, _, _) = code[1]
            else {
                Issue.record("Expected one sentinel constant followed by a compatibility call")
                continue
            }
            #expect(symbol == nil)
            #expect(fixture.interner.resolve(callee) == runtimeName)
            #expect(arguments == [loweredReceiver, zero, zero])
            #expect(fixture.kirArena.exprType(zero) == nil)
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
        }
        #expect(!extractCallees(from: lower(unrelated).1, interner: fixture.interner).contains(runtimeName))
    }

    @Test(arguments: ["any", "none"])
    func selectedKotlinMemberDoesNotUseTheSentinel(_ member: String) throws {
        let context = makeContextFromSource("""
        fun Sequence<Int>.\(member)(): Boolean = false
        fun probe(values: Sequence<Int>) = values.\(member)()
        """, includeStdlib: false)
        try runToKIR(context)
        #expect(!context.diagnostics.hasError)
        let module = try #require(context.kir)
        let function = try findKIRFunction(named: member, in: module, interner: context.interner)
        let probe = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        #expect(probe.contains {
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
            return symbol == function.symbol && arguments.count == 1
        })
        #expect(!extractCallees(from: probe, interner: context.interner).contains("kk_sequence_" + member))
    }
}
