@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowRewriteDecisionTests {
    @Test
    func rewriteCandidateUsesDeclarationAndKnownBridgeFacts() {
        #expect(decision().isRewriteCandidate)
        #expect(decision(hasSymbol: true).isRewriteCandidate == false)
        #expect(decision(hasSymbol: true, symbolIsSynthetic: true).isRewriteCandidate)
        #expect(
            decision(hasSymbol: true, symbolIsSynthetic: true,
                     symbolIsSourceBacked: true, linkNameIsSourceBacked: true)
                .isRewriteCandidate == false
        )
        for bridge in [
            .flowCreate, .flowEmit, .flowCollect, .flowCollectLatest,
            .flowToList, .flowFirst, .flowSingle,
        ] as [LeanFlowRewritePlanner.CalleeTag] {
            #expect(decision(
                hasSymbol: true, callee: bridge
            ).isRewriteCandidate, "known bridge \(bridge) must override a real declaration")
        }
    }

    @Test
    func transformEmitRequiresKnownTagIntegerAndThreeArguments() {
        for tag in [1, 2, 3, 6, 7, 8] + Array(11...18) {
            #expect(decision(
                callee: .flowEmit, argumentCount: 3,
                hasIntegerRuntimeTag: true, runtimeTag: UInt8(tag)
            ).isTransformEmitCall, "runtime tag \(tag) must propagate the Flow result")
        }
        for tag in [0, 4, 5, 9, 10, 19, Int(UInt8.max)] {
            #expect(decision(
                callee: .flowEmit, argumentCount: 3,
                hasIntegerRuntimeTag: true, runtimeTag: UInt8(tag)
            ).isTransformEmitCall == false, "runtime tag \(tag) must stay unknown")
        }
        #expect(decision(
            callee: .flowEmit, argumentCount: 3,
            hasIntegerRuntimeTag: false, runtimeTag: 1
        ).isTransformEmitCall == false)
        #expect(decision(
            callee: .flowEmit, argumentCount: 2,
            hasIntegerRuntimeTag: true, runtimeTag: 1
        ).isTransformEmitCall == false)
        #expect(decision(
            callee: .other, argumentCount: 3,
            hasIntegerRuntimeTag: true, runtimeTag: 1
        ).isTransformEmitCall == false)
    }

    @Test
    func sourceDeclaredFlowCallIsKept() throws {
        let setup = makeSemaModule()
        let interner = setup.interner
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(path: "fixture/flow.kt", contents: Data("fun flow() = 1\n".utf8))
        let flowSymbol = setup.symbols.define(
            kind: .function,
            name: interner.intern("flow"),
            fqName: [interner.intern("fixture"), interner.intern("flow")],
            declSite: SourceRange(
                start: SourceLocation(file: file, offset: 4),
                end: SourceLocation(file: file, offset: 8)
            ),
            visibility: .public
        )
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let result = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .call(
                symbol: flowSymbol, callee: interner.intern("flow"), arguments: [callback],
                result: result, canThrow: false
            ),
        ]

        let lowered = try lower(body, arena: arena, interner: interner, sema: setup.ctx)

        #expect(calls(named: "flow", in: lowered, interner: interner).count == 1)
        #expect(calls(named: "kk_flow_create", in: lowered, interner: interner).isEmpty)
    }

    @Test
    func knownFlowBridgeIsExpandedDespiteADeclaration() throws {
        let setup = makeSemaModule()
        let interner = setup.interner
        let sourceManager = SourceManager()
        let file = sourceManager.addFile(
            path: "fixture/flow_bridge.kt", contents: Data("fun kk_flow_emit() = 1\n".utf8)
        )
        let bridgeSymbol = setup.symbols.define(
            kind: .function,
            name: interner.intern("kk_flow_emit"),
            fqName: [interner.intern("fixture"), interner.intern("kk_flow_emit")],
            declSite: SourceRange(
                start: SourceLocation(file: file, offset: 4),
                end: SourceLocation(file: file, offset: 16)
            ),
            visibility: .public
        )
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let tag = arena.appendExpr(.intLiteral(1))
        let flow = arena.appendTemporary()
        let emitted = arena.appendTemporary()
        let mapped = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: flow, canThrow: false),
            .call(
                symbol: bridgeSymbol, callee: interner.intern("kk_flow_emit"),
                arguments: [flow, callback, tag], result: emitted, canThrow: false
            ),
            .call(
                callee: interner.intern("map"), arguments: [emitted, callback],
                result: mapped, canThrow: false
            ),
        ]

        let lowered = try lower(body, arena: arena, interner: interner, sema: setup.ctx)

        #expect(calls(named: "map", in: lowered, interner: interner).isEmpty)
        #expect(flowEmitTags(in: lowered, arena: arena, interner: interner).contains(1))
    }

    @Test
    func catchAndRetryExpandOnlyForSupportedCallShapes() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let flow = arena.appendTemporary()
        let caught = arena.appendTemporary()
        let retried = arena.appendTemporary()
        let retriedWhen = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: flow, canThrow: false),
            .call(callee: interner.intern("catch"), arguments: [flow, callback], result: caught, canThrow: false),
            .call(callee: interner.intern("retry"), arguments: [caught, callback], result: retried, canThrow: false),
            .call(callee: interner.intern("retryWhen"), arguments: [retried, callback], result: retriedWhen, canThrow: false),
        ]

        let lowered = try lower(body, arena: arena, interner: interner)
        let emitTags = flowEmitTags(in: lowered, arena: arena, interner: interner)

        #expect(calls(named: "catch", in: lowered, interner: interner).isEmpty)
        #expect(calls(named: "retry", in: lowered, interner: interner).isEmpty)
        #expect(calls(named: "retryWhen", in: lowered, interner: interner).isEmpty)
        #expect(emitTags.filter { $0 == 6 || $0 == 7 || $0 == 8 }.count == 3)

        let invalidInterner = StringInterner()
        let invalidArena = KIRArena()
        let invalidCallback = invalidArena.appendExpr(.intLiteral(0))
        let invalidFlow = invalidArena.appendTemporary()
        let invalidCatch = invalidArena.appendTemporary()
        let invalidRetryWhen = invalidArena.appendTemporary()
        let invalidBody: [KIRInstruction] = [
            .call(callee: invalidInterner.intern("flow"), arguments: [invalidCallback], result: invalidFlow, canThrow: false),
            .call(callee: invalidInterner.intern("catch"), arguments: [invalidFlow], result: invalidCatch, canThrow: false),
            .call(callee: invalidInterner.intern("retry"), arguments: [invalidCatch, invalidCallback, invalidCallback], result: nil, canThrow: false),
            .call(callee: invalidInterner.intern("retryWhen"), arguments: [invalidCatch, invalidCallback, invalidCallback, invalidCallback], result: invalidRetryWhen, canThrow: false),
        ]

        let invalidLowered = try lower(invalidBody, arena: invalidArena, interner: invalidInterner)

        #expect(calls(named: "catch", in: invalidLowered, interner: invalidInterner).count == 1)
        #expect(calls(named: "retry", in: invalidLowered, interner: invalidInterner).count == 1)
        #expect(calls(named: "retryWhen", in: invalidLowered, interner: invalidInterner).count == 1)
        #expect(flowEmitTags(in: invalidLowered, arena: invalidArena, interner: invalidInterner).isEmpty)
    }

    @Test
    func runtimeTagsControlFlowResultPropagationInLowering() throws {
        for tag in [1, 2, 3, 6, 7, 8] + Array(11...18) {
            let result = try lowerFlowEmit(tag: .intLiteral(Int64(tag)), argumentCount: 3)
            #expect(result.mapCalls.isEmpty, "known runtime tag \(tag) should allow map lowering")
            #expect(result.emitTags.count == 2)
            #expect(result.emitTags.contains(1))
        }

        for tag in [0, 4, 5, 9, 10, 19, Int(UInt8.max)] {
            let result = try lowerFlowEmit(tag: .intLiteral(Int64(tag)), argumentCount: 3)
            #expect(result.mapCalls.count == 1, "unknown runtime tag \(tag) must not seed a Flow result")
            #expect(result.emitTags.count == 1)
        }

        for result in [
            try lowerFlowEmit(tag: .boolLiteral(true), argumentCount: 3),
            try lowerFlowEmit(tag: .intLiteral(1), argumentCount: 2),
            try lowerFlowEmit(tag: .intLiteral(1), argumentCount: 4),
        ] {
            #expect(result.mapCalls.count == 1)
            #expect(result.emitTags.isEmpty)
        }
    }

    private func decision(
        hasSymbol: Bool = false,
        symbolIsSynthetic: Bool = false,
        symbolIsSourceBacked: Bool = false,
        linkNameIsSourceBacked: Bool = false,
        callee: LeanFlowRewritePlanner.CalleeTag = .other,
        argumentCount: UInt8 = 0,
        hasIntegerRuntimeTag: Bool = false,
        runtimeTag: UInt8 = 0
    ) -> LeanFlowRewritePlanner.Decision {
        LeanFlowRewritePlanner.authoritativeDecision(.init(
            hasSymbol: hasSymbol,
            symbolIsSynthetic: symbolIsSynthetic,
            symbolIsSourceBacked: symbolIsSourceBacked,
            linkNameIsSourceBacked: linkNameIsSourceBacked,
            calleeTag: callee,
            argumentCount: argumentCount,
            hasIntegerRuntimeTag: hasIntegerRuntimeTag,
            runtimeTag: runtimeTag
        ))
    }

    private func lower(
        _ body: [KIRInstruction], arena: KIRArena, interner: StringInterner, sema: SemaModule? = nil
    ) throws -> [KIRInstruction] {
        let functionID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("probe"), params: [],
            returnType: sema?.types.unitType ?? TypeID.invalid,
            body: body + [.returnUnit], isSuspend: false, isInline: false
        )))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [functionID])], arena: arena
        )
        CoroutineLoweringPass().lowerFlowExpressions(
            module: module, ctx: makeKIRContext(interner: interner, sema: sema)
        )
        return try #require(arena.decl(functionID)?.function?.body)
    }

    private func lowerFlowEmit(tag: KIRExprKind, argumentCount: Int) throws -> (
        mapCalls: [KIRInstruction], emitTags: [Int64]
    ) {
        let interner = StringInterner()
        let arena = KIRArena()
        let callback = arena.appendExpr(.intLiteral(0))
        let extra = arena.appendExpr(.intLiteral(0))
        let flow = arena.appendTemporary()
        let emitted = arena.appendTemporary()
        let mapped = arena.appendTemporary()
        let tagExpr = arena.appendExpr(tag)
        var emitArguments = [flow, callback]
        if argumentCount >= 3 { emitArguments.append(tagExpr) }
        if argumentCount >= 4 { emitArguments.append(extra) }
        let body: [KIRInstruction] = [
            .call(callee: interner.intern("flow"), arguments: [callback], result: flow, canThrow: false),
            .call(callee: interner.intern("kk_flow_emit"), arguments: emitArguments, result: emitted, canThrow: false),
            .call(callee: interner.intern("map"), arguments: [emitted, callback], result: mapped, canThrow: false),
        ]
        let lowered = try lower(body, arena: arena, interner: interner)
        return (
            calls(named: "map", in: lowered, interner: interner),
            flowEmitTags(in: lowered, arena: arena, interner: interner)
        )
    }

    private func calls(named name: String, in body: [KIRInstruction], interner: StringInterner) -> [KIRInstruction] {
        body.filter { instruction in
            switch instruction {
            case let .call(_, callee, _, _, _, _, _, _),
                 let .virtualCall(_, callee, _, _, _, _, _, _):
                return interner.resolve(callee) == name
            default:
                return false
            }
        }
    }

    private func flowEmitTags(
        in body: [KIRInstruction], arena: KIRArena, interner: StringInterner
    ) -> [Int64] {
        var integerConstantsByExprRaw: [Int32: Int64] = [:]
        for instruction in body {
            guard case let .constValue(result, .intLiteral(value)) = instruction else { continue }
            integerConstantsByExprRaw[result.rawValue] = value
        }
        return body.compactMap { instruction in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  interner.resolve(callee) == "kk_flow_emit",
                  arguments.count == 3
            else {
                return nil
            }
            if case let .intLiteral(tag)? = arena.expr(arguments[2]) {
                return tag
            }
            if case let .temporary(raw)? = arena.expr(arguments[2]) {
                return integerConstantsByExprRaw[raw]
            }
            return nil
        }
    }
}
