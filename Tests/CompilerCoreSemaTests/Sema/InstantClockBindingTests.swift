@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InstantClockBindingTests {
    @Test
    func clockDispatchAndInstantFactories() throws {
        let sources = [
            """
            import kotlin.time.Clock
            import kotlin.time.Instant

            // KUU-1597 Sema owner: pin Clock.Companion/System singleton types and custom Clock.now.
            class FixedClock : Clock {
                override fun now(): Instant = Instant.fromEpochMilliseconds(1234L)
            }

            fun clockContract() {
                val companion: Clock.Companion = Clock.Companion
                val system: Clock.System = Clock.System
                val asClock: Clock = Clock.System
                val custom: Clock = FixedClock()
                val now: Instant = custom.now()
            }

            fun readClock(clock: Clock): Instant = clock.now()
            """,
            """
            import kotlin.time.Instant
            import kotlin.time.isDistantFuture
            import kotlin.time.isDistantPast

            // KUU-1597 Sema owner: pin Instant factory/parser and boundary-property resolution.
            fun factoryContract() {
                val fromLong: Instant = Instant.fromEpochSeconds(0L, 123_456_789L)
                val fromInt: Instant = Instant.fromEpochSeconds(0L, 123_456_789)
                val parsed: Instant = Instant.parse("1970-01-01T00:00:00.123456789Z")
                val parsedOrNull: Instant? = Instant.parseOrNull("1970-01-01T00:00:00Z")
                val distantPast: Boolean = Instant.DISTANT_PAST.isDistantPast
                val distantFuture: Boolean = Instant.DISTANT_FUTURE.isDistantFuture
            }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let types = sema.types
        func classType(_ name: String) throws -> TypeID {
            let id = try #require(ctx.symbol(name))
            return types.make(.classType(ClassType(classSymbol: id, args: [], nullability: .nonNull)))
        }
        let clock = try classType("kotlin.time.Clock")
        let clockCompanion = try classType("kotlin.time.Clock.Companion")
        let system = try classType("kotlin.time.Clock.System")
        let fixed = try classType("FixedClock")
        let instant = try classType("kotlin.time.Instant")
        let instantCompanion = try classType("kotlin.time.Instant.Companion")
        let charSequence = try classType("kotlin.CharSequence")
        let nullableInstant = types.makeNullable(instant)
        let int = types.intType
        let long = types.longType
        let boolean = types.booleanType
        let expected: [String: (TypeID, [TypeID], TypeID, Int)] = [
            "FixedClock.<init>": (fixed, [], fixed, 1),
            "kotlin.time.Clock.now": (clock, [], instant, 2),
            "kotlin.time.fromEpochMilliseconds": (instantCompanion, [long], instant, 1),
            "kotlin.time.parse": (instantCompanion, [charSequence], instant, 1),
            "kotlin.time.parseOrNull": (instantCompanion, [charSequence], nullableInstant, 1),
            "kotlin.time.DISTANT_PAST.$get": (instantCompanion, [], instant, 1),
            "kotlin.time.DISTANT_FUTURE.$get": (instantCompanion, [], instant, 1),
            "kotlin.time.isDistantPast.$get": (instant, [], boolean, 1),
            "kotlin.time.isDistantFuture.$get": (instant, [], boolean, 1),
        ]
        var calls: [String: Int] = [:]
        var adjustments: [TypeID: Int] = [:]
        var clockRefs: [String: Int] = [:]
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(expr),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            if let binding = sema.bindings.callBinding(for: expr),
               let symbol = sema.symbols.symbol(binding.chosenCallee),
               let signature = sema.symbols.functionSignature(for: binding.chosenCallee) {
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                if let (receiver, params, result, _) = expected[name] {
                    #expect(signature.receiverType == receiver)
                    #expect(signature.parameterTypes == params)
                    #expect(signature.returnType == result)
                    #expect(sema.bindings.exprTypes[expr] == result)
                    calls[name, default: 0] += 1
                } else if name == "kotlin.time.fromEpochSeconds" {
                    #expect(signature.receiverType == instantCompanion)
                    #expect(signature.parameterTypes.count == 2)
                    #expect(signature.parameterTypes.first == long)
                    let adjustment = try #require(signature.parameterTypes.last)
                    #expect(adjustment == int || adjustment == long)
                    #expect(signature.returnType == instant)
                    #expect(sema.bindings.exprTypes[expr] == instant)
                    #expect(signature.valueParameterHasDefaultValues == (adjustment == long ? [false, true] : [false, false]))
                    adjustments[adjustment, default: 0] += 1
                }
            }
            if let ref = sema.bindings.identifierSymbol(for: expr),
               let symbol = sema.symbols.symbol(ref) {
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                if name == "kotlin.time.Clock.Companion" || name == "kotlin.time.Clock.System" {
                    #expect(sema.bindings.exprTypes[expr] == (name.hasSuffix(".System") ? system : clockCompanion))
                    clockRefs[name, default: 0] += 1
                }
            }
        }
        #expect(calls == expected.mapValues { $0.3 })
        #expect(adjustments == [int: 1, long: 1])
        #expect(clockRefs == ["kotlin.time.Clock.Companion": 1, "kotlin.time.Clock.System": 2])
    }
}
