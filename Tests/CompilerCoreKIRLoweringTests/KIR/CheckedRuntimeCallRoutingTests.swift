import Foundation
import RuntimeABI
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CheckedDeepStringCallTests {
    @Test
    func sourceDeclaredRuntimeCallsCarryAndRethrowABIChannel() throws {
        let path = "checked-runtime-probe.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.internal.checkedBridge
        fun main() {}
        fun probe(a: Any?) { checkedBridge(a) }
        """.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/CheckedRuntimeProbe.kt", contents: Data("""
        package kotlin.internal
        @KsSymbolName("__kk_array_contentDeepToString")
        external fun checkedBridge(a: Any?): String
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "CheckedDeepStringCallTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        try BuildKIRPhase().run(context)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let expected: Set<String> = [
            "__kk_array_contentDeepToString",
        ]
        for name in expected {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(spec.parameters.last?.isThrownResult == true)
        }
        var seen: Set<String> = []
        var slots: Set<KIRExprID> = []
        for instruction in body {
            guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = instruction else { continue }
            let name = context.interner.resolve(callee)
            guard expected.contains(name) else { continue }
            seen.insert(name)
            #expect(canThrow)
            slots.insert(try #require(thrownResult))
        }
        #expect(seen == expected)
        let rethrownSlots = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .rethrow(value) = instruction else { return nil }
            return value
        })
        #expect(slots.isSubset(of: rethrownSlots))
    }
}

@Suite
struct CheckedCollectionConversionsTests {
    @Test(arguments: ["toList", "toTypedArray"])
    func compatibilityCallPropagatesIteratorExceptions(operation: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let isList = operation == "toList"
        let receiverType: TypeID
        if isList {
            receiverType = fixture.types.anyType
        } else {
            let set = defineSemanticSymbol(in: fixture, kind: .interface, fqName: ["kotlin", "collections", "Set"])
            receiverType = fixture.types.make(.classType(ClassType(
                classSymbol: set, args: [.invariant(fixture.types.intType)], nullability: .nonNull
            )))
        }
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        fixture.bindings.markCollectionExpr(receiver)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)
        let name = interner.intern(operation)
        let expr = appendTypedExpr(
            .memberCall(receiver: receiver, callee: name, typeArgs: [], args: [], range: range),
            type: fixture.types.anyType, fixture: fixture
        )
        var instructions: [KIRInstruction] = []
        let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
            expr, receiverExpr: receiver, calleeName: name, args: [], ast: fixture.ast,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
            prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
            loweredReceiverOverride: loweredReceiver
        )
        guard case let .call(symbol, callee, operands, returned, canThrow, thrownResult, _, _) = try #require(instructions.first) else {
            Issue.record("Expected receiver-only conversion runtime call")
            return
        }
        #expect(symbol == nil)
        #expect(interner.resolve(callee) == (isList ? "__kk_collection_toList" : "__kk_collection_toTypedArray"))
        #expect(operands == [loweredReceiver])
        #expect(returned == result)
        #expect(canThrow)
        let thrown = try #require(thrownResult)
        try #require(instructions.count == 6)
        guard case let .jumpIfNotNull(_, rethrowLabel) = instructions[1],
              case let .jump(continueLabel) = instructions[2]
        else {
            Issue.record("Expected checked conversion continuation and rethrow labels")
            return
        }
        #expect(Array(instructions.dropFirst()) == [
            .jumpIfNotNull(value: thrown, target: rethrowLabel),
            .jump(continueLabel), .label(rethrowLabel),
            .rethrow(value: thrown), .label(continueLabel),
        ])
        #expect(rethrowLabel == continueLabel + 1)
        #expect(fixture.driver.ctx.makeLoopLabel() == rethrowLabel + 1)
    }
}

@Suite
struct RuntimeThrownChannelQueryTests {
    @Test
    func resultFamilyUsesRegisteredThrownChannelWithoutChangingCapturePolicy() {
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let lowerer = driver.callLowerer
        let interner = StringInterner()
        // Catching operations retain their local exception-capture policy even
        // though the underlying runtime signature has an exception channel.
        let captureLocally: Set<String> = [
            "kk_runtime_result_run_catching", "kk_runtime_result_recover_catching",
        ]
        for spec in RuntimeABISpec.resultFunctions {
            let callee = interner.intern(spec.name)
            let expected = spec.isThrowing && spec.parameters.last?.isThrownResult == true
            #expect(lowerer.needsThrownChannel(calleeName: callee, interner: interner) == expected)
            #expect(lowerer.shouldRethrowThrownChannelResult(calleeName: callee, interner: interner)
                == (expected && !captureLocally.contains(spec.name)))
        }
    }

    @Test
    func nonChannelEffectsAreNotExplicitThrownRoutes() {
        let driver = KIRLoweringDriver(ctx: KIRLoweringContext())
        let lowerer = driver.callLowerer
        let interner = StringInterner()
        let effectsWithoutChannel = RuntimeABISpec.allFunctions.filter {
            $0.isThrowing && $0.parameters.last?.isThrownResult != true
        }
        #expect(!effectsWithoutChannel.isEmpty)
        for spec in effectsWithoutChannel {
            let callee = interner.intern(spec.name)
            #expect(!lowerer.needsThrownChannel(calleeName: callee, interner: interner))
            #expect(!lowerer.shouldRethrowThrownChannelResult(calleeName: callee, interner: interner))
        }
    }
}
