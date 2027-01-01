import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

extension SequenceNoneCallbackABIContractTests {
    @Test
    func zeroArgumentNoneRequiresItsOwnDeclaration() throws {
        _ = try semaContext(from: """
        fun direct(values: Sequence<Int>) = values.none()
        fun safe(values: Sequence<Int>?) = values?.none()
        fun extra(values: Sequence<Int>) = values.none(1, 2)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "none", count: 3)],
            includeStdlib: false)

        _ = try semaContext(from: """
        fun Sequence<Int>.none(predicate: (Int) -> Boolean): Boolean = predicate(7)
        fun direct(values: Sequence<Int>) = values.none()
        fun safe(values: Sequence<Int>?) = values?.none()
        """, expecting: [.error("KSWIFTK-SEMA-0480", containing: "No value passed for parameter 'predicate'", count: 2)],
            includeStdlib: false)
    }

    @Test
    func zeroArgumentNonePassesOnlyTheReceiverToTheSelectedDeclaration() throws {
        let ctx = try kirContext(from: """
        fun <T> Sequence<T>.none(): Boolean = true
        fun direct(values: Sequence<Int>): Boolean = values.none()
        fun safe(values: Sequence<Int>?): Boolean? = values?.none()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let selected = try findKIRFunction(named: "none", in: module, interner: ctx.interner)
        for name in ["direct", "safe"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(to: selected.symbol, in: body)
            try #require(calls.count == 1)
            #expect(calls[0].arguments.count == 1)
            #expect(!kirCalls(in: body).contains { ctx.interner.resolve($0.callee) == "kk_sequence_none" })
        }
    }

    @Test
    func unresolvedNoneKeepsOnlyThePredicateRoute() {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let sequence = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: sequence, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let receiver = appendTypedExpr(.nameRef(interner.intern("values"), makeRange()), type: receiverType, fixture: fixture)
        let lowerer = fixture.driver.callLowerer
        let name = interner.intern("none")
        #expect(lowerer.sequenceMemberCompatibilityCallee(
            memberName: name, receiverExpr: receiver, receiverType: receiverType,
            sourceArgumentCount: 0, sema: fixture.sema, interner: interner
        ) == nil)
        for arity in [-1, 0, 1, 2] {
            let route = lowerer.unresolvedSyntheticMemberCallee(
                memberName: name, receiverExpr: receiver, receiverType: receiverType,
                argumentCount: arity, sema: fixture.sema, interner: interner
            )
            #expect(route == (arity == 1 ? interner.intern("kk_sequence_none") : nil))
        }
    }
}
