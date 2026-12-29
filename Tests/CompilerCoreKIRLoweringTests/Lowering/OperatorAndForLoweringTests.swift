#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

// swiftformat:disable trailingCommas

@Suite
struct OperatorAndForLoweringTests {

    @Test
    func testOperatorLoweringKeepsPrintlnWhenNoTypeInfo() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let (module, declID) = makeModule(
            body: [
                .call(callee: interner.intern("println"), arguments: [v0], result: v1, canThrow: false),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try OperatorLoweringPass().run(module: module, ctx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(callees.contains("println"), "println should remain when no type info is available")
    }

    @Test
    func testOperatorLoweringLeavesPrintlnUnchanged() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let sema = makeSemaModule(types: types).ctx

        let arg = arena.appendExpr(.temporary(0), type: types.charType)
        let result = arena.appendExpr(.temporary(1), type: types.unitType)
        let (module, declID) = makeModule(
            body: [
                .call(callee: interner.intern("println"), arguments: [arg], result: result, canThrow: false),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner, sema: sema)

        try OperatorLoweringPass().run(module: module, ctx: ctx)

        let body = bodyInDecl(declID, module: module)
        #expect(body.count == 2)

        guard case let .call(_, loweredCallee, _, loweredResult, _, _, _, _) = body[0] else {
            Issue.record("Expected first lowered instruction to be a call")
            return
        }
        #expect(loweredCallee == interner.intern("println"))
        #expect(loweredResult == result)
    }

    @Test
    func testOperatorLoweringRewritesIntBinaryAddToRuntimeCall() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let (module, declID) = makeModule(
            body: [
                .binary(op: .add, lhs: v0, rhs: v1, result: v2),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try OperatorLoweringPass().run(module: module, ctx: ctx)

        let body = bodyInDecl(declID, module: module)
        let hasBinaryAdd = body.contains { instruction in
            if case .binary(.add, _, _, _) = instruction { return true }
            return false
        }
        #expect(!hasBinaryAdd, "Binary .add should be rewritten to runtime call")

    }

    @Test
    func testOperatorLoweringRewritesNullAssertToRuntimeCall() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let (module, declID) = makeModule(
            body: [
                .nullAssert(operand: v0, result: v1),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try OperatorLoweringPass().run(module: module, ctx: ctx)

        let body = bodyInDecl(declID, module: module)
        let hasNullAssert = body.contains { instruction in
            if case .nullAssert = instruction { return true }
            return false
        }
        #expect(!hasNullAssert, "nullAssert should be rewritten to runtime call")
    }

    @Test
    func testOperatorLoweringUsesStructuralEqualityForAnyVsDoubleLiteral() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let sema = makeSemaModule(types: types).ctx

        let lhs = arena.appendExpr(.temporary(0), type: types.anyType)
        let rhs = arena.appendExpr(.doubleLiteral(3.0), type: types.make(.primitive(.double, .nonNull)))
        let result = arena.appendExpr(.temporary(1), type: types.make(.primitive(.boolean, .nonNull)))
        let (module, declID) = makeModule(
            body: [
                .binary(op: .equal, lhs: lhs, rhs: rhs, result: result),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner, sema: sema)

        try OperatorLoweringPass().run(module: module, ctx: ctx)

        let body = bodyInDecl(declID, module: module)
        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(
            !callees.contains(LoweringTestRuntime.name("int_to_double_bits")),
            "An Any-typed operand must not be reinterpreted as raw Int bits, got callees: \(callees)"
        )
        // The equality operation must receive a boxed value, not the raw Double bits.
        let (arguments, callResult) = try #require(body.compactMap { instruction -> ([KIRExprID], KIRExprID?)? in
            guard case let .call(_, _, arguments, callResult, _, _, _, _) = instruction,
                  callResult == result else { return nil }
            return (arguments, callResult)
        }.last)
        #expect(arguments.count == 2)
        #expect(arguments.first == lhs, "Structural equality should keep the Any operand unconverted")
        #expect(callResult == result)
        let boxed = try #require(arguments.last)
        #expect(boxed != rhs)
        #expect(body.contains {
            if case let .call(_, _, inputs, output, _, _, _, _) = $0 {
                return inputs == [rhs] && output == boxed
            }
            return false
        })
    }

    @Test
    func testOperatorLoweringWidensIntToDoubleWithCorrectIntermediateType() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let sema = makeSemaModule(types: types).ctx

        let lhs = arena.appendExpr(.temporary(0), type: types.make(.primitive(.int, .nonNull)))
        let rhs = arena.appendExpr(.doubleLiteral(0.6), type: types.make(.primitive(.double, .nonNull)))
        let result = arena.appendExpr(.temporary(1), type: types.make(.primitive(.boolean, .nonNull)))
        let (module, declID) = makeModule(
            body: [
                .binary(op: .lessOrEqual, lhs: lhs, rhs: rhs, result: result),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner, sema: sema)

        try OperatorLoweringPass().run(module: module, ctx: ctx)

        let body = bodyInDecl(declID, module: module)
        guard case let .call(_, _, conversionArgs, convertedResult, _, _, _, _) = body.first(
            where: { if case let .call(_, _, arguments, _, _, _, _, _) = $0 { arguments == [lhs] } else { false } }
        ) else {
            Issue.record("Expected a conversion of the Int operand, got: \(body)")
            return
        }
        #expect(conversionArgs == [lhs])
        let convertedResultID = try #require(convertedResult)
        let convertedType = try #require(module.arena.exprType(convertedResultID))
        #expect(
            types.kind(of: convertedType) == .primitive(.double, .nonNull),
            "The widened Int operand must be typed as Double, not left as the comparison's Boolean result type"
        )
        #expect(body.contains {
            if case let .call(_, _, arguments, output, _, _, _, _) = $0 {
                return arguments == [convertedResultID, rhs] && output == result
            }
            return false
        })
    }

    @Test
    func testOperatorLoweringShouldRunReturnsFalseForEmptyModule() {
        let interner = StringInterner()
        let arena = KIRArena()
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        _ = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        #expect(!OperatorLoweringPass().shouldRun(module: module, ctx: ctx))
    }

    @Test
    func testOperatorLoweringShouldRunReturnsTrueForBinaryInstruction() {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [.binary(op: .add, lhs: v0, rhs: v1, result: v2)],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        #expect(OperatorLoweringPass().shouldRun(module: module, ctx: ctx))
    }

    @Test
    func testForLoweringRewritesKkForLoweredToHasNextNextLoop() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let v2 = arena.appendExpr(.temporary(2))
        let (module, declID) = makeModule(
            body: [
                .call(callee: LoweringTestRuntime.callee("range_iterator", interner: interner), arguments: [v0], result: v1, canThrow: false),
                .call(callee: interner.intern(LoweringTestRuntime.intrinsic("for_lowered")), arguments: [v1], result: v2, canThrow: false),

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try ForLoweringPass().run(module: module, ctx: ctx)

        let callees = calleesInDecl(declID, module: module, interner: interner)
        #expect(!callees.contains(LoweringTestRuntime.intrinsic("for_lowered")), "The for-loop marker should be rewritten")
    }

    @Test
    func testForLoweringShouldRunReturnsFalseWithNoForMarker() {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(callee: interner.intern("someFunction"), arguments: [v0], result: v1, canThrow: false),

                .returnUnit
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        #expect(!ForLoweringPass().shouldRun(module: module, ctx: ctx))
    }

    @Test
    func testForLoweringShouldRunReturnsTrueForKkForLoweredCall() {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [
                .call(callee: interner.intern(LoweringTestRuntime.intrinsic("for_lowered")), arguments: [v0], result: v1, canThrow: false)
            ],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        #expect(ForLoweringPass().shouldRun(module: module, ctx: ctx))
    }

    @Test
    func testNormalizeBlocksShouldRunReturnsFalseForNoBlocks() {
        let interner = StringInterner()
        let arena = KIRArena()
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        #expect(!NormalizeBlocksPass().shouldRun(module: module, ctx: ctx))
    }

    @Test
    func testNormalizeBlocksShouldRunReturnsTrueForBeginBlock() {
        let interner = StringInterner()
        let arena = KIRArena()
        let fn = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: TypeSystem().unitType,
            body: [.beginBlock, .returnUnit, .endBlock],
            isSuspend: false,
            isInline: false
        )
        let declID = arena.appendDecl(.function(fn))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        let ctx = makeKIRContext(interner: interner)

        #expect(NormalizeBlocksPass().shouldRun(module: module, ctx: ctx))
    }

    @Test
    func testNormalizeBlocksRemovesBeginAndEndBlock() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let v0 = arena.appendExpr(.temporary(0))
        let v1 = arena.appendExpr(.temporary(1))
        let (module, declID) = makeModule(
            body: [
                .beginBlock,
                .call(callee: interner.intern("foo"), arguments: [v0], result: v1, canThrow: false),
                .endBlock,

                .returnUnit
            ],
            interner: interner,
            arena: arena
        )
        let ctx = makeKIRContext(interner: interner)

        try NormalizeBlocksPass().run(module: module, ctx: ctx)

        let body = bodyInDecl(declID, module: module)
        let hasBeginBlock = body.contains { if case .beginBlock = $0 { return true }; return false }
        let hasEndBlock = body.contains { if case .endBlock = $0 { return true }; return false }
        #expect(!hasBeginBlock, "beginBlock should be removed by NormalizeBlocksPass")
        #expect(!hasEndBlock, "endBlock should be removed by NormalizeBlocksPass")
    }

    @Test(arguments: 0..<8)
    func testNormalizeBlocksKeepsSkipAndRepairRoutes(flags: Int) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let hasMarkers = flags & 1 != 0
        let hasReturn = flags & 2 != 0
        let needsLocationRepair = flags & 4 != 0
        let location = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 0), offset: 10),
            end: SourceLocation(file: FileID(rawValue: 0), offset: 11)
        )
        let nops = Array(repeating: KIRInstruction.nop, count: 64)
        let body: [KIRInstruction] = nops + (hasMarkers ? [.beginBlock, .endBlock] : []) + (hasReturn ? [.returnUnit] : [])
        var function = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("main"), params: [],
            returnType: TypeSystem().unitType, body: body, isSuspend: false, isInline: false,
            instructionLocations: Array(repeating: location, count: body.count)
        )
        // Exercise the existing location-repair route, not the initializer's alignment precondition.
        if needsLocationRepair { function.instructionLocations = [location] }
        let declID = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
        try NormalizeBlocksPass().run(module: module, ctx: makeKIRContext(interner: interner))
        let normalized = try #require(arena.decl(declID)?.function)
        #expect(normalized.body == nops + [.returnUnit])
        let expectedLocations: [SourceRange?] = needsLocationRepair
            ? [location] + Array(repeating: nil, count: 64)
            : Array(repeating: location, count: 64) + [hasReturn ? location : nil]
        #expect(normalized.instructionLocations == expectedLocations)
    }

    // swiftformat:enable trailingCommas
}
#endif
