import RuntimeABI
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceCountDeclarationTests {
    @Test
    func countRequiresTheMatchingDeclaration() throws {
        _ = try semaContext(from: """
        fun direct(values: Sequence<Int>) = values.count()
        fun safe(values: Sequence<Int>?) = values?.count()
        fun predicate(values: Sequence<Int>, p: (Int) -> Boolean) = values.count(p)
        fun extra(values: Sequence<Int>, p: (Int) -> Boolean) = values.count(p, p)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "count", count: 4)],
            includeStdlib: false)
        _ = try semaContext(from: """
        fun Sequence<Int>.count(predicate: (Int) -> Boolean): Int = if (predicate(7)) 1 else 0
        fun missing(values: Sequence<Int>): Int = values.count()
        """, expecting: [.error("KSWIFTK-SEMA-0480", containing: "No value passed for parameter 'predicate'")],
            includeStdlib: false)
    }

    @Test
    func declaredCountKeepsItsOwnReceiverAndReturnType() throws {
        let ctx = try kirContext(from: """
        fun <T> Sequence<T>.count(): String = "local"
        fun direct(values: Sequence<Int?>): String = values.count()
        fun safe(values: Sequence<Int?>?): String? = values?.count()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let selected = try findKIRFunction(named: "count", in: module, interner: ctx.interner)
        for name in ["direct", "safe"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(to: selected.symbol, in: body)
            try #require(calls.count == 1)
            #expect(calls[0].arguments.count == 1)
            #expect(!kirCalls(in: body).contains { ctx.interner.resolve($0.callee) == "kk_sequence_count" })
        }
    }

    @Test
    func unresolvedSequenceCountCannotUseAnIterableBridge() {
        #expect(StdlibSurfaceSpec.collectionHOFMember(ownerKind: .sequence, memberName: "count", arity: 0) == nil)
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let owner = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequence = fixture.types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let param = defineSemanticSymbol(in: fixture, kind: .typeParameter, fqName: ["probe", "S"])
        fixture.symbols.setTypeParameterUpperBounds([sequence], for: param)
        let bounded = fixture.types.make(.typeParam(TypeParamType(symbol: param, nullability: .nonNull)))
        let lowerer = fixture.driver.callLowerer
        let count = interner.intern("count")
        for type in [sequence, bounded] {
            let receiver = appendTypedExpr(.nameRef(interner.intern("values"), makeRange()), type: type, fixture: fixture)
            fixture.bindings.markCollectionExpr(receiver)
            for arity in 0...2 {
                #expect(lowerer.sequenceMemberCompatibilityCallee(
                    memberName: count, receiverExpr: receiver, receiverType: type,
                    sourceArgumentCount: arity, sema: fixture.sema, interner: interner
                ) == nil)
                #expect(lowerer.unresolvedSyntheticMemberCallee(
                    memberName: count, receiverExpr: receiver, receiverType: type,
                    argumentCount: arity, sema: fixture.sema, interner: interner
                ) == nil)
            }
        }
    }
}
