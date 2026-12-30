@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct FloatingRangeMembershipResolutionTests {
    @Test func endpointsArePropertiesNotInventedFunctions() throws {
        _ = try semaContext(from: """
        fun closedDouble() = (0.0..1.0).start()
        fun closedFloat() = (0f..1f).endInclusive()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "start", count: 1),
                         .error("KSWIFTK-SEMA-0024", containing: "endInclusive", count: 1)],
            includeStdlib: false)
    }

    @Test func rejectsIncompatibleOrMislabelledArguments() throws {
        _ = try semaContext(from: """
        fun closedMismatch(): Boolean = (0.0..1.0).contains("never")
        fun openMismatch(): Boolean = (0.0..<1.0).contains("never")
        fun closedWrongLabel(): Boolean = (0.0..1.0).contains(wrong = 0.5)
        fun openWrongLabel(): Boolean = (0.0..<1.0).contains(wrong = 0.5)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "contains", count: 4)],
            includeStdlib: false)
    }
}

extension FloatingRangeMembershipResolutionTests {
    @Test func retainsAnApplicableUserExtension() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            interface ClosedFloatingPointRange<T> {
                fun contains(value: T): Boolean
            }
            """,
            """
        import kotlin.ranges.ClosedFloatingPointRange
        fun ClosedFloatingPointRange<Double>.contains(word: String): String = word
        fun check(): String = (0.0..1.0).contains("extension")
        """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let candidates = sema.symbols.lookupAll(fqName: [ctx.interner.intern("contains")])
        let symbol = try #require(candidates.first)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == symbol })
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        #expect(body.contains { instruction in
            if case let .call(chosen, _, _, _, _, _, _, _) = instruction { return chosen == symbol }
            return false
        })
    }
}

#if canImport(Testing)
@Suite
struct RangeMemberFallbackEligibilityTests {
    @Test func integralRangeEndpointsDoNotSupplyFunctionFallbacks() throws {
        let ctx = try semaContext(from: """
        fun invalidStart() = (1..3).start()
        fun invalidInclusiveEnd() = (1L..3L).endInclusive()
        fun invalidExclusiveEnd() = (1..<3).endExclusive()
        fun invalidEndAlias() = (1u..3u).end()
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 4)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 4)
    }

    @Test func nominalRangeDoesNotInventMissingEndpointProperty() throws {
        _ = try semaContext(from: [
            "package kotlin.ranges; class IntRange",
            "fun endpoint(range: IntRange): Int = range.first",
        ], expecting: [.error("KSWIFTK-SEMA-0024", containing: "first")], includeStdlib: false)

        // The ordinary declared property owns its actual type, including safe
        // access. The no-declaration bootstrap primitive range remains valid.
        _ = try semaContext(from: [
            "package kotlin.ranges; class IntRange(val first: String)",
            """
            fun endpoint(range: IntRange): String = range.first
            fun safe(range: IntRange?): String? = range?.first
            """,
        ], includeStdlib: false)
        _ = try semaContext(from: """
        fun bare(): Int = (1..3).first
        fun wide(): Long = (1L..3L).last
        fun chars(): Char = ('a'..'b').first
        """, includeStdlib: false)
    }

    @Test func crossTypeContainsCandidateTablesRejectMissingAndWrongAritySignatures() {
        let fixture = makeTypeCheckFixture()
        let types = fixture.types
        let checker = fixture.driver.callChecker
        let signed: [TypeID] = [types.byteType, types.longType, types.shortType]
        let unsigned: [TypeID] = [types.ubyteType, types.ulongType, types.ushortType]
        let other: [TypeID] = [types.intType, types.uintType, types.charType, types.stringType]
        for (index, parameter) in (signed + unsigned + other).enumerated() {
            let name = fixture.interner.intern("candidate\(index)")
            let symbol = fixture.symbols.define(
                kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public
            )
            #expect(!checker.isIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema))
            #expect(!checker.isUIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema))
            fixture.symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.booleanType), for: symbol)
            #expect(!checker.isIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema))
            #expect(!checker.isUIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema))
            fixture.symbols.setFunctionSignature(FunctionSignature(parameterTypes: [parameter], returnType: types.booleanType), for: symbol)
            #expect(checker.isIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema) == signed.contains(parameter))
            #expect(checker.isUIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema) == unsigned.contains(parameter))
            fixture.symbols.setFunctionSignature(FunctionSignature(parameterTypes: [parameter, parameter], returnType: types.booleanType), for: symbol)
            #expect(!checker.isIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema))
            #expect(!checker.isUIntRangeCrossTypeContainsCandidate(symbol, sema: fixture.sema))
        }
    }

    @Test func resolvesRangeAndProgressionCalls() throws {
        let ctx = try semaContext(from: """
        fun intRange(r: IntRange): List<List<Int>> = r.windowed(size = 2, partialWindows = true)
        fun intProgression(p: IntProgression): Int? = p.firstOrNull { it > 1 }
        fun longRange(r: LongRange, n: Int): Boolean = r.contains(n)
        fun longProgression(p: LongProgression): Long? = p.firstOrNull()
        fun charRange(r: CharRange): List<Char> = r.map { c -> c }
        fun charProgression(): Char? = ('c' downTo 'a').firstOrNull()
        fun uintRange(r: UIntRange): List<List<UInt>> = r.windowed(2)
        fun uintProgression(p: UIntProgression): List<List<UInt>> = p.windowed(2, 1, true)
        fun ulongRange(r: ULongRange, n: UInt): Boolean = r.contains(n)
        fun ulongProgression(p: ULongProgression): List<List<ULong>> = p.windowed(2, 1)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let list = try #require(ctx.symbol("kotlin.collections.List"))
        let elementTypes: [String: TypeID] = [
            "IntRange": sema.types.intType, "UIntRange": sema.types.uintType,
            "UIntProgression": sema.types.uintType, "ULongProgression": sema.types.ulongType,
        ]
        var checked = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, _, range) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "windowed",
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let receiverType = try #require(sema.bindings.exprType(for: receiver))
            let result = try #require(sema.bindings.exprType(for: id))
            guard case let .classType(receiverClass) = sema.types.kind(of: receiverType),
                  let owner = sema.symbols.symbol(receiverClass.classSymbol),
                  case let .classType(outer) = sema.types.kind(of: result),
                  let innerType = outer.args.first?.projectionComponents.type,
                  case let .classType(inner) = sema.types.kind(of: innerType)
            else {
                Issue.record("Expected a nominal range and nested List result")
                continue
            }
            let element = try #require(elementTypes[ctx.interner.resolve(owner.name)])
            #expect(outer.classSymbol == list)
            #expect(inner.classSymbol == list)
            #expect(inner.args.first?.projectionComponents.type == element)
            checked += 1
        }
        #expect(checked == elementTypes.count)
    }

    @Test func unsignedRangesAndProgressionsResolveBundledOverloads() throws {
        let receivers = [
            ("UIntRange", "UInt", "2"),
            ("UIntProgression", "UInt", "2"),
            ("ULongRange", "ULong", "2L"),
            ("ULongProgression", "ULong", "2L"),
        ]
        let source = receivers.map { receiver, element, step in
            """
            fun exercise\(receiver)(r: \(receiver)) {
                val iterator: Iterator<\(element)> = r.iterator()
                val progression: \(element)Progression = r step \(step)
                val taken: List<\(element)> = r.take(3)
                val dropped: List<\(element)> = r.drop(2)
                val chunks: List<List<\(element)>> = r.chunked(3)
                val windows: List<List<\(element)>> = r.windowed(step = 2, size = 3, partialWindows = true)
            }
            """
        }.joined(separator: "\n")
        _ = try semaContext(from: source, includeStdlib: true)
    }

    @Test func windowedArgumentsUseDeclaredParameterSlots() throws {
        let ctx = try semaContext(from: """
        fun windows(r: IntRange) {
            r.windowed(4, partialWindows = false)
            r.windowed(4, step = 2, true)
            r.windowed(step = 2, size = 4)
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let windowed = ctx.interner.intern("windowed")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr in
            guard case let .memberCall(_, name, _, args, range) = expr,
                  name == windowed,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else {
                return nil as (ExprID, [CallArgument])?
            }
            return (ExprID(rawValue: Int32(index)), args)
        }

        let expectedMappings = [[0: 0, 1: 2], [0: 0, 1: 1, 2: 2], [0: 1, 1: 0]]
        try #require(calls.count == expectedMappings.count)
        for ((id, args), mapping) in zip(calls, expectedMappings) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes == [sema.types.intType, sema.types.intType, sema.types.booleanType])
            #expect(binding.parameterMapping == mapping)
            for (index, arg) in args.enumerated() {
                let slot = try #require(mapping[index])
                #expect(sema.bindings.exprType(for: arg.expr) == signature.parameterTypes[slot])
            }
        }
    }

    @Test func sameNameUserExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun LongRange.map(marker: String): String = marker
        fun use(r: LongRange): String = r.map(marker = "user")
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userMap = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("map")]))
        let userBindings = ast.arena.exprs.indices.filter {
            sema.bindings.callBinding(for: ExprID(rawValue: Int32($0)))?.chosenCallee == userMap
        }
        #expect(userBindings.count == 1)
    }
}
#endif
