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
struct CompiledKIRStructureTests {
    @Test
    func compiledKIRPreservesBranchesCallsAndSourceRanges() throws {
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
        #expect(function.sourceRange != nil)
        #expect(function.instructionLocations.contains { $0 != nil })

        let labels = Set(function.body.compactMap { instruction -> Int32? in
            guard case let .label(label) = instruction else { return nil }
            return label
        })
        var branchCount = 0
        var callCount = 0
        for instruction in function.body {
            switch instruction {
            case let .jumpIfEqual(lhs, rhs, target):
                branchCount += 1
                #expect(labels.contains(target))
                #expect(arena.expr(lhs) != nil)
                #expect(arena.expr(rhs) != nil)
            case let .jump(target):
                branchCount += 1
                #expect(labels.contains(target))
            case let .call(_, callee, arguments, result, _, _, _, _)
                where context.interner.resolve(callee) == "combine":
                callCount += 1
                #expect(arguments.count == 2)
                #expect(result != nil)
            default:
                break
            }
        }
        #expect(branchCount > 0)
        #expect(callCount == 2)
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

@Suite
struct KIRFingerprintSymbolOrdinalTests {
    @Test
    func equalBaseKeysUseDefinitionOrderAcrossLookupAndQueryOrder() {
        let (_, symbols, types, interner) = makeSemaModule()
        let arena = KIRArena()
        let name = interner.intern("same")
        func define(_ fqName: [InternedString]) -> SymbolID {
            symbols.define(kind: .function, name: name, fqName: fqName, declSite: nil, visibility: .public)
        }
        let first = define([name])
        let differentSignature = define([name])
        symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.unitType), for: differentSignature)
        let second = define([name])
        let otherOwner = define([interner.intern("other"), name])
        let third = define([name])
        let canonicalizer = KIRCanonicalizer(arena: arena, interner: interner, symbols: symbols, types: types)

        #expect(canonicalizer.symbolKey(third) == "function|same#2")
        #expect(canonicalizer.symbolKey(first) == "function|same#0")
        #expect(canonicalizer.symbolKey(second) == "function|same#1")
        #expect(canonicalizer.symbolKey(differentSignature) == "function|same(_;)Unit")
        #expect(canonicalizer.symbolKey(otherOwner) == "function|other.same")
        #expect(canonicalizer.symbolKey(third) == "function|same#2")
    }
}
#endif
