import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceConstrainOnceFallbackTests {
    @Test
    func recoveryEmitsOnlyReceiverWithNonThrowingABI() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let sequenceName = interner.intern("Sequence")
        let sequence = symbols.define(
            kind: .interface,
            name: sequenceName,
            fqName: [interner.intern("kotlin"), interner.intern("sequences"), sequenceName],
            declSite: nil,
            visibility: .public
        )
        let sequenceType = types.make(.classType(ClassType(
            classSymbol: sequence,
            args: [.invariant(types.intType)],
            nullability: .nullable
        )))
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        let lowerer = CallLowerer(driver: KIRLoweringDriver(ctx: KIRLoweringContext()))
        let receiver = KIRExprID(rawValue: 3)
        let result = KIRExprID(rawValue: 4)
        let nullableSequence = ExprID(rawValue: 0)
        let markedIterable = ExprID(rawValue: 1)
        let unrelated = ExprID(rawValue: 2)
        sema.bindings.bindExprType(nullableSequence, type: sequenceType)
        sema.bindings.markCollectionExpr(markedIterable)

        func instructions(
            for expression: ExprID,
            argumentCount: Int = 0,
            sourceBacked: Bool = false
        ) -> [KIRInstruction] {
            var instructions: [KIRInstruction] = []
            let emitted = lowerer.emitUnresolvedSequenceConstrainOnce(
                receiverExpr: expression,
                memberName: interner.intern("constrainOnce"),
                sourceArgumentCount: argumentCount,
                hasSourceBackedFunctionBinding: sourceBacked,
                receiver: receiver,
                result: result,
                sema: sema,
                interner: interner,
                instructions: &instructions
            )
            #expect(emitted == !instructions.isEmpty)
            return instructions
        }

        for expression in [nullableSequence, markedIterable] {
            let instruction = try #require(instructions(for: expression).first)
            guard case let .call(symbol, callee, arguments, returned, canThrow, thrown, _, _) = instruction else {
                Issue.record("Expected one receiver-only compatibility call")
                continue
            }
            #expect(symbol == nil)
            #expect(interner.resolve(callee) == "kk_sequence_constrainOnce")
            #expect(arguments == [receiver])
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
        }
        #expect(instructions(for: unrelated).isEmpty)
        #expect(instructions(for: nullableSequence, argumentCount: 1).isEmpty)
        #expect(instructions(for: nullableSequence, sourceBacked: true).isEmpty)
    }
}
