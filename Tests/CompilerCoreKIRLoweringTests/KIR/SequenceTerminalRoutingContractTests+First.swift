import RuntimeABI
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceFirstDeclarationTests {
    @Test(arguments: ["first", "firstOrNull"])
    func receiverOnlyCallsRequireTheMatchingDeclaration(_ member: String) throws {
        _ = try semaContext(from: """
        fun direct(values: Sequence<Int>) = values.\(member)()
        fun safe(values: Sequence<Int>?) = values?.\(member)()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: member, count: 2)], includeStdlib: false)
        _ = try semaContext(from: """
        fun Sequence<Int>.\(member)(predicate: (Int) -> Boolean): Int = if (predicate(7)) 7 else 0
        fun missing(values: Sequence<Int>) = values.\(member)()
        """, expecting: [.error("KSWIFTK-SEMA-0480", containing: "No value passed for parameter 'predicate'")],
            includeStdlib: false)
    }

    @Test(arguments: ["first", "firstOrNull"])
    func declaredOverloadsRejectInvalidArguments(_ member: String) throws {
        _ = try semaContext(from: """
        fun <T> Sequence<T>.\(member)(): String = "head"
        fun <T> Sequence<T>.\(member)(predicate: (T) -> Boolean): String = "match"
        fun valid(values: Sequence<Int>, p: (Int) -> Boolean): String = values.\(member)(p)
        fun extra(values: Sequence<Int>, p: (Int) -> Boolean) = values.\(member)(p, p)
        fun unrelated(values: Sequence<Int>) = values.\(member)<String>()
        """, expecting: [
            .error("KSWIFTK-SEMA-0002", containing: "No viable overload"),
            .error("KSWIFTK-TYPE-0001", containing: "Int <: String"),
        ], includeStdlib: false)
    }

    @Test(arguments: ["first", "firstOrNull"])
    func genericCallsKeepTheDeclaredResultAndReceiver(_ member: String) throws {
        let ctx = try kirContext(from: """
        fun <T> Sequence<T>.\(member)(): String = "local"
        fun direct(values: Sequence<Int?>): String = values.\(member)()
        fun safe(values: Sequence<Int?>?): String? = values?.\(member)()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selected = try findKIRFunction(named: member, in: module, interner: ctx.interner)
        let bindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == selected.symbol }
        #expect(bindings.count == 2)
        #expect(bindings.allSatisfy { $0.substitutedTypeArguments == [sema.types.makeNullable(sema.types.intType)] })
        for name in ["direct", "safe"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(to: selected.symbol, in: body)
            try #require(calls.count == 1)
            #expect(calls[0].arguments.count == 1)
            #expect(!extractCallees(from: body, interner: ctx.interner).contains("kk_sequence_" + member))
        }
    }

    @Test(arguments: ["first", "firstOrNull"])
    func unresolvedCallsCannotReachAReceiverOnlyBridge(_ member: String) {
        #expect(StdlibSurfaceSpec.collectionHOFMember(ownerKind: .sequence, memberName: member, arity: 0) == nil)
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let owner = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "sequences", "Sequence"])
        let sequence = fixture.types.make(.classType(ClassType(
            classSymbol: owner, args: [.invariant(fixture.types.intType)], nullability: .nonNull
        )))
        let lowerer = fixture.driver.callLowerer
        let name = interner.intern(member)
        for type in [sequence, fixture.types.anyType] {
            let receiver = appendTypedExpr(.nameRef(interner.intern("values"), makeRange()), type: type, fixture: fixture)
            if type != sequence {
                fixture.bindings.markCollectionExpr(receiver)
            }
            for arity in 0...2 {
                #expect(lowerer.sequenceMemberCompatibilityCallee(
                    memberName: name, receiverExpr: receiver, receiverType: type,
                    sourceArgumentCount: arity, sema: fixture.sema, interner: interner
                ) == nil)
                #expect(lowerer.unresolvedSyntheticMemberCallee(
                    memberName: name, receiverExpr: receiver, receiverType: type,
                    argumentCount: arity, sema: fixture.sema, interner: interner
                ) == nil)
            }
            var instructions: [KIRInstruction] = []
            let result = lowerer.lowerLegacySequenceIterableZeroArgFallback(
                receiverExpr: receiver, calleeName: name, args: [], sema: fixture.sema,
                arena: fixture.kirArena, interner: interner, isSourceBackedTerminalCall: false,
                loweredReceiverID: fixture.kirArena.appendTemporary(type: type),
                result: fixture.kirArena.appendTemporary(type: fixture.types.anyType),
                instructions: &instructions
            )
            #expect(result == nil)
            #expect(instructions.isEmpty)
        }
    }
}
