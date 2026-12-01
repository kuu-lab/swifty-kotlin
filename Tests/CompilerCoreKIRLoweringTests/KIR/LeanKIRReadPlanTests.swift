#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LeanKIRReadPlanTests {
    @Test
    func compiledKIRRoundTripsWithBranchesCallsAndSourceRanges() throws {
        let context = try kirContext(from: """
        fun choose(value: Int, fallback: Int): Int {
            if (value == 0) return combine(fallback, value)
            return combine(value, fallback)
        }

        fun combine(first: Int, second: Int): Int = first - second
        """, includeStdlib: false)
        let arena = try #require(context.kir?.arena)
        let index = try #require(arena.declarations.firstIndex { declaration in
            guard case let .function(function) = declaration else { return false }
            return context.interner.resolve(function.name) == "choose"
        })
        let functionID = KIRDeclID(rawValue: Int32(index))
        guard case let .function(function)? = arena.decl(functionID) else {
            Issue.record("Missing compiled choose function")
            return
        }
        let input = try KIRReadInput(functionID: functionID, arena: arena)
        let output = try LeanParser.kirReadPlan(input.words)
        #expect(Array(output.prefix(input.words.count)) == input.words)

        let plan = try LeanKIRReadPlan.read(functionID: functionID, in: arena)
        #expect(plan.functionID == functionID)
        #expect(plan.instructions.count == function.body.count)
        #expect(function.sourceRange != nil)
        #expect(function.instructionLocations.contains { $0 != nil })
        #expect(plan.expressionIDs.contains { arena.exprType($0) != nil })
        #expect(Set(plan.expressionIDs).count == plan.expressionIDs.count)

        let labels = Dictionary(uniqueKeysWithValues: function.body.enumerated().compactMap { index, instruction -> (Int32, Int)? in
            if case let .label(label) = instruction { return (label, index) }
            return nil
        })
        var branchCount = 0
        var callCount = 0
        for (index, row) in plan.instructions.enumerated() {
            let resolvedOperands = row.operands.map { $0.map { plan.expressionIDs[$0] } }
            switch function.body[index] {
            case let .jumpIfEqual(lhs, rhs, target):
                branchCount += 1
                #expect(row.branch == labels[target])
                #expect(row.fallthroughIndex == index + 1)
                #expect(resolvedOperands == [lhs, rhs])
            case let .jump(target):
                branchCount += 1
                #expect(row.branch == labels[target])
                #expect(row.fallthroughIndex == nil)
            case let .call(_, callee, arguments, result, _, thrownResult, _, _)
                where context.interner.resolve(callee) == "combine":
                callCount += 1
                #expect(resolvedOperands == [result, thrownResult] + arguments.map(Optional.some))
            case let .returnValue(value):
                #expect(row.branch == nil)
                #expect(row.fallthroughIndex == nil)
                #expect(resolvedOperands == [value])
            default:
                break
            }
        }
        #expect(branchCount > 0)
        #expect(callCount == 2)
    }

    @Test
    func preservesSparseArenaReferencesAndAllCallSlots() throws {
        let arena = KIRArena()
        let receiver = arena.appendExpr(.symbolRef(SymbolID(rawValue: -7)), type: TypeID(rawValue: 9))
        _ = arena.appendExpr(.longLiteral(-1))
        let argument = arena.appendExpr(.doubleLiteral(-0.0))
        let thrown = arena.appendTemporary(type: TypeID(rawValue: 10))
        let callee = InternedString(rawValue: 5)
        let location = CompilerCore.SourceRange(
            start: CompilerCore.SourceLocation(file: FileID(rawValue: 2), offset: 11),
            end: CompilerCore.SourceLocation(file: FileID(rawValue: 2), offset: 26)
        )
        let function = KIRFunction(
            symbol: SymbolID(rawValue: -8), name: InternedString(rawValue: 3),
            params: [KIRParameter(symbol: SymbolID(rawValue: -7), type: TypeID(rawValue: 9))],
            returnType: TypeID(rawValue: 1),
            body: [
                .call(symbol: SymbolID(rawValue: -9), callee: callee, arguments: [argument, receiver, argument],
                      result: nil, canThrow: true, thrownResult: thrown, isSuperCall: true,
                      qualifiedSuperType: SymbolID(rawValue: -10)),
                .virtualCall(callee: callee, receiver: receiver, arguments: [argument], result: nil,
                             canThrow: false, dispatch: .itableDynamic(interfaceTypeID: -1, methodSlot: 4)),
                .returnIfEqual(lhs: receiver, rhs: receiver),
                .returnUnit,
            ], isSuspend: true, isInline: true, isInlineOnly: true, isTailrec: true,
            sourceRange: location, instructionLocations: [location, nil, nil, nil]
        )
        let id = arena.appendDecl(.function(function))
        let plan = try LeanKIRReadPlan.read(functionID: id, in: arena)
        #expect(plan.expressionIDs == [receiver, argument, thrown])
        #expect(plan.instructions.map(\.operands) == [[nil, 2, 1, 0, 1], [nil, nil, 0, 1], [0, 0], []])
        #expect(plan.instructions.map(\.fallthroughIndex) == [1, 2, 3, nil])
        #expect(plan.instructions.allSatisfy { $0.branch == nil })
        #expect(try LeanKIRReadPlan.read(functionID: id, in: arena) == plan)
    }

    @Test
    func rejectsIncompleteOrInconsistentWireTables() throws {
        let none = UInt64.max
        let header: [UInt64] = [1, 0, 0, 0, 0, 0, none, 0]
        let expression: [UInt64] = [7, 4, 7, 1]
        let body: [UInt64] = [
            3,
            5, 3, 2, 7, 7, 0, 2, 11, 2, 13,
            3, 3, 0, 0, none,
            18, none, 0, 0, none,
        ]
        let valid = header + [1] + expression + body
        let result = try LeanParser.kirReadPlan(valid)
        #expect(Array(result.dropFirst(valid.count)) == [3, 1, 1, 0, 0, none, 2, none, none])

        for end in valid.indices {
            #expect(throws: LeanKIRReadPlan.Failure.invalidTable) {
                try LeanParser.kirReadPlan(Array(valid.prefix(end)))
            }
        }
        let malformed = [
            valid + [0],
            header + [0] + body,
            header + [2] + expression + expression + body,
            header + [1] + expression + [1, 4, 3, 0, 0, none],
            header + [0, 2, 3, 3, 0, 0, none, 3, 3, 0, 0, none],
            header + [0, 1, 20, none, 0, 0, none],
            header + [0, 1, 10, none, 2, none, none, 5, none, 0, 2, 0, none, none],
        ]
        for table in malformed {
            #expect(throws: LeanKIRReadPlan.Failure.invalidTable) {
                try LeanParser.kirReadPlan(table)
            }
        }
    }

    @Test
    func reportsUnsupportedInstructionsAndBrokenArenaInputs() throws {
        let arena = KIRArena()
        func add(_ body: [KIRInstruction]) -> KIRDeclID {
            arena.appendDecl(.function(KIRFunction(
                symbol: SymbolID(rawValue: 0), name: InternedString(rawValue: 0), params: [],
                returnType: TypeID(rawValue: 0), body: body, isSuspend: false, isInline: false
            )))
        }
        let unsupported: [KIRInstruction] = [
            .jump(-10), .nonLocalReturn(nil), .beginNonLocalReturnScope(value: .invalid, target: 1),
            .endNonLocalReturnScope, .resumeNonLocalReturn(.invalid),
            .beginFinallyCleanup(skipping: 0), .endFinallyCleanup, .beginFinallyGuard, .endFinallyGuard,
        ]
        for instruction in unsupported {
            let id = add([.nop, instruction])
            #expect(throws: LeanKIRReadPlan.Failure.unsupportedInstruction(index: 1, instruction)) {
                try LeanKIRReadPlan.read(functionID: id, in: arena)
            }
        }
        let missing = add([.returnValue(.invalid)])
        #expect(throws: LeanKIRReadPlan.Failure.missingExpression(.invalid)) {
            try LeanKIRReadPlan.read(functionID: missing, in: arena)
        }
        let empty = try LeanKIRReadPlan.read(functionID: add([]), in: arena)
        #expect(empty.instructions.isEmpty)
        #expect(empty.expressionIDs.isEmpty)

        let badLocations = add([.nop])
        arena.transformFunctions { function in
            var function = function
            function.instructionLocations = []
            return function
        }
        #expect(throws: LeanKIRReadPlan.Failure.locationCountMismatch) {
            try LeanKIRReadPlan.read(functionID: badLocations, in: arena)
        }
    }
}
#endif
