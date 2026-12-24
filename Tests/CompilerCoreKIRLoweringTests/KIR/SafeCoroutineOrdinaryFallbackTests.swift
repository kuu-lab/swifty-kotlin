@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SafeCoroutineOrdinaryFallbackTests {
    @Test
    func safeAndOrdinaryUseTheSameNominalCompatibilityDispatch() throws {
        let cases: [(String, String, Int, String)] = [
            ("Deferred", "await", 0, "kk_kxmini_async_await"),
            ("Job", "join", 0, "kk_job_join"),
            ("Job", "awaitCompletion", 0, "kk_job_await_completion"),
            ("Job", "cancel", 0, "kk_job_cancel"),
            ("Job", "cancel", 1, "kk_job_cancel_with_cause"),
            ("Job", "complete", 0, "kk_job_complete"),
            ("Job", "completeExceptionally", 1, "kk_job_complete_exceptionally"),
            ("Job", "isActive", 0, "kk_job_is_active"),
            ("Job", "isCompleted", 0, "kk_job_is_completed"),
            ("Job", "isCancelled", 0, "kk_job_is_cancelled"),
        ]
        for (owner, name, arity, expectedLink) in cases {
            let fixture = makeKIRDirectLoweringFixture()
            let nominal = defineSemanticSymbol(in: fixture, kind: .interface,
                                               fqName: ["kotlinx", "coroutines", owner])
            let receiverType = fixture.types.make(.classType(ClassType(
                classSymbol: nominal, nullability: .nullable
            )))
            let receiver = appendTypedExpr(.nameRef(fixture.interner.intern("receiver"), makeRange()),
                                           type: receiverType, fixture: fixture)
            let receiverID = fixture.kirArena.appendTemporary(type: receiverType)
            let args = (0..<arity).map { _ in
                CallArgument(expr: appendTypedExpr(.nullLiteral(makeRange()),
                                                  type: fixture.types.nullableAnyType, fixture: fixture))
            }
            let callee = fixture.interner.intern(name)
            let expr = appendSafeMemberExpr(receiver: receiver, callee: callee, args: args,
                                            type: fixture.types.nullableAnyType, fixture: fixture)
            let ordinary = fixture.driver.callLowerer.loweredMemberCalleeName(
                chosenCallee: nil, fallback: callee, receiverExpr: receiver,
                argumentCount: arity + 1, sourceArgumentCount: arity,
                sema: fixture.sema, interner: fixture.interner
            )
            #expect(fixture.interner.resolve(ordinary) == expectedLink)
            var emit = KIRLoweringEmitContext()
            _ = fixture.driver.callLowerer.lowerSafeMemberCallExpr(
                expr, receiverExpr: receiver, calleeName: callee, args: args,
                shared: fixture.makeShared(), emit: &emit, precomputedReceiverID: receiverID
            )
            let callIndex = try #require(emit.instructions.firstIndex {
                guard case let .call(_, actual, _, _, _, _, _, _) = $0 else { return false }
                return actual == ordinary
            })
            guard case let .call(_, _, loweredArgs, _, _, _, _, _) = emit.instructions[callIndex] else {
                Issue.record("Expected ordinary compatibility call")
                continue
            }
            #expect(loweredArgs.count == arity + 1)
            #expect(loweredArgs.first == receiverID)
            #expect(loweredArgs.filter { $0 == receiverID }.count == 1)
            let nullGuard = try #require(emit.instructions.firstIndex {
                if case let .jumpIfNotNull(value, _) = $0 { return value == receiverID }
                return false
            })
            #expect(nullGuard < callIndex)
            if let argument = loweredArgs.dropFirst().first {
                let argumentEvaluation = try #require(emit.instructions.firstIndex {
                    if case let .constValue(result, _) = $0 { return result == argument }
                    return false
                })
                #expect(nullGuard < argumentEvaluation && argumentEvaluation < callIndex)
            }
        }
    }

    @Test(arguments: ["Job", "Deferred", "Other"])
    func unrelatedReceiverDoesNotAcquireCoroutineABIFromMemberSpelling(_ owner: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let nominal = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["example", owner])
        let receiverType = fixture.types.make(.classType(ClassType(
            classSymbol: nominal, nullability: .nullable
        )))
        let receiver = appendTypedExpr(.nameRef(fixture.interner.intern("receiver"), makeRange()),
                                       type: receiverType, fixture: fixture)
        let callee = fixture.interner.intern("cancel")
        let expr = appendSafeMemberExpr(receiver: receiver, callee: callee, args: [],
                                        type: fixture.types.nullableAnyType, fixture: fixture)
        let ordinary = fixture.driver.callLowerer.loweredMemberCalleeName(
            chosenCallee: nil, fallback: callee, receiverExpr: receiver, argumentCount: 0,
            sourceArgumentCount: 0, sema: fixture.sema, interner: fixture.interner
        )
        #expect(ordinary == callee)
        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerSafeMemberCallExpr(
            expr, receiverExpr: receiver, calleeName: callee, args: [],
            shared: fixture.makeShared(), emit: &emit,
            precomputedReceiverID: fixture.kirArena.appendTemporary(type: receiverType)
        )
        let callees = extractCallees(from: emit.instructions, interner: fixture.interner)
        #expect(!callees.contains("kk_job_cancel"))
        #expect(callees.contains("cancel"))
    }
}
