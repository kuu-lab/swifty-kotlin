@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension FlowScopeOwnershipTests {
    @Test
    func infersFreshReturnsAcrossRequeuedCallersAndCopyCycles() {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let firstCopy = arena.appendTemporary()
        let secondCopy = arena.appendTemporary()
        let unrelated = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let factory = SymbolID(rawValue: 1)
        let middle = SymbolID(rawValue: 2)
        let caller = SymbolID(rawValue: 3)
        let cycleA = SymbolID(rawValue: 4)
        let cycleB = SymbolID(rawValue: 5)

        func forward(to callee: SymbolID) -> [KIRInstruction] {
            [
                .call(symbol: callee, callee: interner.intern("forward"), arguments: [], result: root, canThrow: false),
                .returnValue(root),
            ]
        }
        let factoryBody: [KIRInstruction] = [
            .copy(from: firstCopy, to: secondCopy),
            .copy(from: secondCopy, to: firstCopy),
            .copy(from: root, to: firstCopy),
            .call(callee: LoweringTestRuntime.callee("flow_create", interner: interner), arguments: [callback],
                  result: root, canThrow: false),
            .loadGlobal(result: unrelated, symbol: factory),
            .storeGlobal(value: unrelated, symbol: factory),
            .returnValue(secondCopy),
        ]

        let module = freshFlowModule(arena: arena, interner: interner, bodies: [
            (factory, factoryBody), (middle, forward(to: factory)), (caller, forward(to: middle)),
            (cycleA, forward(to: cycleB)), (cycleB, forward(to: cycleA)),
        ])
        let inferred = CoroutineLoweringPass().freshFlowFunctions(module: module, ctx: makeKIRContext(interner: interner))
        #expect(inferred == [factory, middle, caller])
    }

    enum FreshReturnBlocker: CaseIterable {
        case borrowedCopy, conditionalReturn, unitReturn, nonLocalReturn, uncoveredReturn
    }

    @Test(arguments: FreshReturnBlocker.allCases)
    func excludesFreshReturnsWithBorrowedWritesOrSpecialReturns(blocker: FreshReturnBlocker) {
        let interner = StringInterner()
        let arena = KIRArena()
        let root = arena.appendTemporary()
        let borrowed = arena.appendTemporary()
        let callback = arena.appendExpr(.intLiteral(0))
        let factory = SymbolID(rawValue: 1)
        let blockingInstruction: KIRInstruction = switch blocker {
        case .borrowedCopy: .copy(from: borrowed, to: root)
        case .conditionalReturn: .returnIfEqual(lhs: borrowed, rhs: callback)
        case .unitReturn: .returnUnit
        case .nonLocalReturn: .nonLocalReturn(root, target: .function(factory))
        case .uncoveredReturn: .returnValue(borrowed)
        }
        let body: [KIRInstruction] = [
            .call(callee: LoweringTestRuntime.callee("flow_create", interner: interner), arguments: [callback],
                  result: root, canThrow: false),
            blockingInstruction,
            .returnValue(root),
        ]

        let module = freshFlowModule(arena: arena, interner: interner, bodies: [(factory, body)])
        let inferred = CoroutineLoweringPass().freshFlowFunctions(module: module, ctx: makeKIRContext(interner: interner))
        #expect(inferred.isEmpty)
    }

    private func freshFlowModule(
        arena: KIRArena, interner: StringInterner, bodies: [(SymbolID, [KIRInstruction])]
    ) -> KIRModule {
        let declarations = bodies.map { symbol, body in
            arena.appendDecl(.function(KIRFunction(
                symbol: symbol, name: interner.intern("function"), params: [],
                returnType: .invalid, body: body, isSuspend: false, isInline: false
            )))
        }
        return KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
    }
}
