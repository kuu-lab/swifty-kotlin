#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct KIRDumpFormatTests {
    static func makeModule() -> (KIRModule, StringInterner, SymbolTable) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let callee = symbols.define(
            kind: .function, name: interner.intern("callee"),
            fqName: [interner.intern("pkg"), interner.intern("callee")],
            declSite: nil, visibility: .public, flags: []
        )
        let owner = symbols.define(
            kind: .class, name: interner.intern("Owner"),
            fqName: [interner.intern("pkg"), interner.intern("Owner")],
            declSite: nil, visibility: .public, flags: []
        )
        let arena = KIRArena()
        let r: [KIRExprID] = (0 ..< 4).map { _ in arena.appendTemporary(type: types.anyType) }
        let constants: [KIRExprKind] = [
            .intLiteral(-7), .longLiteral(Int64.max), .uintLiteral(UInt64.max), .ulongLiteral(3),
            .floatLiteral(1.5), .doubleLiteral(-0.0), .doubleLiteral(.infinity), .doubleLiteral(.nan),
            .doubleLiteral(0.1), .doubleLiteral(1e300), .charLiteral(65), .boolLiteral(false),
            .stringLiteral(interner.intern("a\"b")), .symbolRef(callee), .symbolRef(SymbolID(rawValue: -42)),
            .externSymbolAddress(interner.intern("kk_extern")), .temporary(9), .null, .unit,
        ]
        let binaryOps: [KIRBinaryOp] = [
            .add, .subtract, .multiply, .divide, .modulo, .equal, .notEqual, .lessThan,
            .lessOrEqual, .greaterThan, .greaterOrEqual, .logicalAnd, .logicalOr,
        ]
        let unaryOps: [KIRUnaryOp] = [.not, .unaryPlus, .unaryMinus]
        var body: [KIRInstruction] = [.nop, .beginBlock, .label(1), .jump(2), .jumpIfEqual(lhs: r[0], rhs: r[1], target: 3)]
        body += constants.map { .constValue(result: r[0], value: $0) }
        body += binaryOps.map { .binary(op: $0, lhs: r[0], rhs: r[1], result: r[2]) }
        body += unaryOps.map { .unary(op: $0, operand: r[0], result: r[1]) }
        body += [
            .nullAssert(operand: r[0], result: r[1]),
            .call(symbol: nil, callee: interner.intern("kk_plain"), arguments: [], result: nil, canThrow: false),
            .call(
                symbol: callee, callee: interner.intern("callee"), arguments: [r[0], r[1]], result: r[2],
                canThrow: true, thrownResult: r[3], isSuperCall: true, qualifiedSuperType: owner
            ),
            .virtualCall(
                symbol: callee, callee: interner.intern("v"), receiver: r[0], arguments: [r[1]],
                result: r[2], canThrow: false, dispatch: .vtable(slot: 4)
            ),
            .virtualCall(
                symbol: nil, callee: interner.intern("i"), receiver: r[0], arguments: [], result: nil,
                canThrow: true, thrownResult: r[3], dispatch: .itable(interfaceSlot: 1, methodSlot: 2)
            ),
            .virtualCall(
                callee: interner.intern("d"), receiver: r[0], arguments: [r[1], r[2]], result: r[3],
                canThrow: false, dispatch: .itableDynamic(interfaceTypeID: -5, methodSlot: 6)
            ),
            .jumpIfNotNull(value: r[0], target: 7),
            .copy(from: r[0], to: r[1]),
            .storeGlobal(value: r[0], symbol: owner),
            .loadGlobal(result: r[1], symbol: owner),
            .rethrow(value: r[2]),
            .returnIfEqual(lhs: r[0], rhs: r[1]),
            .nonLocalReturn(r[0], target: .function(callee)),
            .nonLocalReturn(nil, target: .importedFunction(interner.intern("imported"))),
            .nonLocalReturn(r[1]),
            .nonLocalReturn(nil),
            .beginFinallyGuard,
            .beginNonLocalReturnScope(value: r[0], target: 8, function: .function(callee)),
            .beginNonLocalReturnScope(value: r[1], target: 9),
            .endNonLocalReturnScope,
            .resumeNonLocalReturn(r[2]),
            .beginFinallyCleanup(skipping: 2),
            .endFinallyCleanup,
            .endFinallyGuard,
            .endBlock,
            .returnValue(r[3]),
            .returnUnit,
        ]
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: callee, name: interner.intern("callee"), params: [KIRParameter(symbol: callee, type: types.anyType)],
            returnType: types.anyType, body: body, isSuspend: true, isInline: false
        )))
        _ = arena.appendDecl(.global(KIRGlobal(symbol: owner, type: types.anyType)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
        _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: SymbolID(rawValue: 999))))
        let module = KIRModule(files: [], arena: arena)
        module.recordLowering("NormalizeBlocks")
        module.recordLowering("ABILowering")
        return (module, interner, symbols)
    }

    @Test
    func testDumpFormatIsStable() {
        let (module, interner, symbols) = Self.makeModule()
        let dump = module.dump(interner: interner, symbols: symbols)
        #expect(dump == Self.expected)
    }

    @Test
    func testEmptyModulesKeepJoinedSeparatorSemantics() {
        let interner = StringInterner()
        let empty = KIRModule(files: [], arena: KIRArena())
        #expect(empty.dump(interner: interner, symbols: nil) == "")
        empty.recordLowering("NormalizeBlocks")
        #expect(empty.dump(interner: interner, symbols: nil) == "lowerings: NormalizeBlocks")
    }

    @Test(arguments: [1, 7, 64, 1 << 20])
    func testStreamedChunksConcatenateToDump(chunkBytes: Int) {
        let (module, interner, symbols) = Self.makeModule()
        var chunks: [String] = []
        module.dump(interner: interner, symbols: symbols, chunkBytes: chunkBytes) { chunks.append($0) }
        #expect(chunks.joined() == Self.expected)
        #expect(!chunks.contains(""))
        if chunkBytes > 1 {
            #expect(chunks.dropLast().allSatisfy { $0.utf8.count >= chunkBytes })
        }
    }

    @Test
    func testParallelRenderingKeepsDeclarationOrder() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let owner = symbols.define(
            kind: .class, name: interner.intern("Owner"),
            fqName: [interner.intern("Owner")], declSite: nil, visibility: .public, flags: []
        )
        let arena = KIRArena()
        var expectedLines: [String] = []
        for index in 0 ..< 600 {
            switch index % 3 {
            case 0:
                let name = interner.intern("fn\(index)")
                _ = arena.appendDecl(.function(KIRFunction(
                    symbol: SymbolID(rawValue: Int32(index)), name: name, params: [], returnType: types.unitType,
                    body: [.label(Int32(index)), .returnUnit], isSuspend: false, isInline: false
                )))
                expectedLines += [
                    "decl[\(index)] function #\(index) fn\(index) params=0 suspend=false inline=false",
                    "  label L\(index)",
                    "  returnUnit",
                ]
            case 1:
                _ = arena.appendDecl(.global(KIRGlobal(symbol: owner, type: types.anyType)))
                expectedLines.append("decl[\(index)] global")
            default:
                _ = arena.appendDecl(.nominalType(KIRNominalType(symbol: owner)))
                expectedLines.append("decl[\(index)] type Owner")
            }
        }
        let module = KIRModule(files: [], arena: arena)
        let expected = expectedLines.joined(separator: "\n")
        #expect(module.dump(interner: interner, symbols: symbols) == expected)
        var chunks: [String] = []
        module.dump(interner: interner, symbols: symbols, chunkBytes: 100) { chunks.append($0) }
        #expect(chunks.joined() == expected)
    }

    static let expected = #"""
    decl[0] function #0 callee params=1 suspend=true inline=false
      nop
      beginBlock
      label L1
      jump L2
      jumpIfEqual r0, r1 -> L3
      const r0=intLiteral(-7)
      const r0=longLiteral(9223372036854775807)
      const r0=uintLiteral(18446744073709551615)
      const r0=ulongLiteral(3)
      const r0=floatLiteral(1.5)
      const r0=doubleLiteral(-0.0)
      const r0=doubleLiteral(inf)
      const r0=doubleLiteral(nan)
      const r0=doubleLiteral(0.1)
      const r0=doubleLiteral(1e+300)
      const r0=charLiteral(65)
      const r0=boolLiteral(false)
      const r0=stringLiteral("a"b")
      const r0=symbolRef(s0)
      const r0=symbolRef(s-42)
      const r0=externSymbolAddress("kk_extern")
      const r0=temporary(9)
      const r0=null
      const r0=unit
      binary add r0, r1 -> r2
      binary subtract r0, r1 -> r2
      binary multiply r0, r1 -> r2
      binary divide r0, r1 -> r2
      binary modulo r0, r1 -> r2
      binary equal r0, r1 -> r2
      binary notEqual r0, r1 -> r2
      binary lessThan r0, r1 -> r2
      binary lessOrEqual r0, r1 -> r2
      binary greaterThan r0, r1 -> r2
      binary greaterOrEqual r0, r1 -> r2
      binary logicalAnd r0, r1 -> r2
      binary logicalOr r0, r1 -> r2
      unary not r0 -> r1
      unary unaryPlus r0 -> r1
      unary unaryMinus r0 -> r1
      nullAssert r0 -> r1
      call kk_plain symbol=_ args=[] ret=_ thrown=false
      call callee symbol=callee args=[r0, r1] ret=r2 thrown=true thrownResult=r3 super=1 qualifiedSuper=1
      virtualCall v symbol=callee receiver=r0 args=[r1] ret=r2 thrown=false dispatch=vtable[4]
      virtualCall i symbol=_ receiver=r0 args=[] ret=_ thrown=true thrownResult=r3 dispatch=itable[1:2]
      virtualCall d symbol=_ receiver=r0 args=[r1, r2] ret=r3 thrown=false dispatch=itableDynamic[-5:6]
      jumpIfNotNull r0 -> L7
      copy r0 -> r1
      storeGlobal r0 -> s1
      loadGlobal s1 -> r1
      rethrow r2
      returnIfEqual r0, r1
      nonLocalReturn r0 target=function(s0)
      nonLocalReturnUnit target=importedFunction("imported")
      nonLocalReturn r1
      nonLocalReturnUnit
      beginFinallyGuard
      beginNonLocalReturnScope r0, L8 function=function(s0)
      beginNonLocalReturnScope r1, L9
      endNonLocalReturnScope
      resumeNonLocalReturn r2
      beginFinallyCleanup skipping=2
      endFinallyCleanup
      endFinallyGuard
      endBlock
      return r3
      returnUnit
    decl[1] global
    decl[2] type Owner
    decl[3] type
    lowerings: NormalizeBlocks, ABILowering
    """#
}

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

@Suite
struct KirDumpSkippedBundledObjectLazyInitTests {
    /// `.kirDump` skips bundled stdlib bodies, so a user default argument that
    /// mentions a skipped bundled object must not leave an unresolved lazy-init
    /// guard behind (kotlinx.html's `measureTime(timeSource = TimeSource.Monotonic)`).
    @Test
    func kirDumpDropsLazyInitGuardForSkippedBundledObject() throws {
        _ = try loweringContext(from: """
        import kotlin.time.TimeSource

        fun defaultTimeSource(timeSource: TimeSource = TimeSource.Monotonic): TimeSource = timeSource

        fun main() { defaultTimeSource() }
        """, includeStdlib: true)
    }
}
#endif
