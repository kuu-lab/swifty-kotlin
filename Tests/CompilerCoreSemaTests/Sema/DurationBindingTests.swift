@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DurationBindingTests {
    @Test
    func companionFactoriesAndArithmeticOverloads() throws {
        let source = """
        import kotlin.time.Duration
        import kotlin.time.DurationUnit
        import kotlin.time.Duration.Companion.days
        import kotlin.time.Duration.Companion.hours
        import kotlin.time.Duration.Companion.microseconds
        import kotlin.time.Duration.Companion.milliseconds
        import kotlin.time.Duration.Companion.minutes
        import kotlin.time.Duration.Companion.nanoseconds
        import kotlin.time.Duration.Companion.seconds

        // KUU-1597 Sema owner: pin numeric Duration companion extension overloads and convert signature.
        @OptIn(kotlin.time.ExperimentalTime::class)
        fun factoryContract() {
            val values: List<Duration> = listOf(
                1.nanoseconds, 1L.nanoseconds, 1.5.nanoseconds,
                1.microseconds, 1L.microseconds, 1.5.microseconds,
                1.milliseconds, 1L.milliseconds, 1.5.milliseconds,
                1.seconds, 1L.seconds, 1.5.seconds,
                1.minutes, 1L.minutes, 1.5.minutes,
                1.hours, 1L.hours, 1.5.hours,
                1.days, 1L.days, 1.5.days,
            )
            val converted: Double = Duration.Companion.convert(1.5, DurationUnit.SECONDS, DurationUnit.MILLISECONDS)
        }

        // KUU-1597 Sema owner: pin Duration arithmetic, conversion overloads, and toComponents callback arities.
        fun arithmeticContract() {
            val duration: Duration = 1_500.milliseconds
            val scaled: Duration = duration * 1.5
            val divided: Duration = duration / 2.0
            val seconds: Long = duration.toComponents { wholeSeconds: Long, nanos: Int ->
                wholeSeconds * 1_000_000_000L + nanos
            }
            val minutes: Long = duration.toComponents { wholeMinutes: Long, wholeSeconds: Int, nanos: Int ->
                wholeMinutes * 60L + wholeSeconds + nanos / 1_000_000_000L
            }
            val hours: Long = duration.toComponents { wholeHours: Long, wholeMinutes: Int, wholeSeconds: Int, nanos: Int ->
                wholeHours * 3_600L + wholeMinutes * 60L + wholeSeconds + nanos / 1_000_000_000L
            }
            val days: Long = duration.toComponents { wholeDays: Long, wholeHours: Int, wholeMinutes: Int, wholeSeconds: Int, nanos: Int ->
                wholeDays * 86_400L + wholeHours * 3_600L + wholeMinutes * 60L + wholeSeconds + nanos / 1_000_000_000L
            }
            val secondsAsDouble: Double = scaled.toDouble(DurationUnit.SECONDS)
            val millisecondsAsLong: Long = divided.toLong(DurationUnit.MILLISECONDS)
            val secondsAsInt: Int = duration.toInt(DurationUnit.SECONDS)
            val formatted: String = duration.toString(DurationUnit.SECONDS, 2)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let types = sema.types
        func classType(_ name: String) throws -> TypeID {
            let id = try #require(ctx.symbol(name))
            return types.make(.classType(ClassType(classSymbol: id, args: [], nullability: .nonNull)))
        }
        let duration = try classType("kotlin.time.Duration")
        let unit = try classType("kotlin.time.DurationUnit")
        let companion = try classType("kotlin.time.Duration.Companion")
        let int = types.intType
        let long = types.longType
        let double = types.doubleType
        let string = types.stringType
        let units = ["nanoseconds", "microseconds", "milliseconds", "seconds", "minutes", "hours", "days"]
        let expectedGetters = units.flatMap { unit in [int, long, double].map { "\(unit):\($0)" } }
            + ["milliseconds:\(int)"]
        let prefix = "kotlin.time.Duration.Companion."
        let simpleCalls: [String: (TypeID, [TypeID], TypeID)] = [
            "kotlin.time.times": (duration, [double], duration),
            "kotlin.time.div": (duration, [double], duration),
            "kotlin.time.toDouble": (duration, [unit], double),
            "kotlin.time.toLong": (duration, [unit], long),
            "kotlin.time.toInt": (duration, [unit], int),
            "kotlin.time.toString": (duration, [unit, int], string),
            prefix + "convert": (companion, [double, unit, unit], double),
        ]
        var getters: [String] = []
        var arities: [Int] = []
        var calls: [String] = []
        var lists = 0
        var optIns = 0
        let listID = try #require(ctx.symbol("kotlin.collections.List"))
        for (expr, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(expr),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  let sig = sema.symbols.functionSignature(for: binding.chosenCallee)
            else { continue }
            let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            if name.hasPrefix(prefix), name.hasSuffix(".$get") {
                let getter = String(name.dropFirst(prefix.count).dropLast(5))
                let receiver = try #require(sig.receiverType)
                #expect(sig.parameterTypes.isEmpty)
                #expect(sig.returnType == duration)
                #expect(sema.bindings.exprTypes[expr] == duration)
                getters.append("\(getter):\(receiver)")
            } else if let (receiver, params, result) = simpleCalls[name] {
                #expect(sig.receiverType == receiver)
                #expect(sig.parameterTypes == params)
                #expect(sig.returnType == result)
                #expect(sema.bindings.exprTypes[expr] == result)
                if name == "kotlin.time.toString" {
                    #expect(sig.valueParameterHasDefaultValues == [false, true])
                }
                calls.append(name)
            } else if name == "kotlin.time.toComponents" {
                #expect(sig.receiverType == duration)
                #expect(sig.parameterTypes.count == 1)
                let lambda = try #require(sig.parameterTypes.first)
                guard case let .functionType(function) = types.kind(of: lambda) else {
                    Issue.record("Expected toComponents callback function type")
                    continue
                }
                #expect(function.params.first == long)
                #expect(function.params.dropFirst().allSatisfy { $0 == int })
                #expect(binding.substitutedTypeArguments == [long])
                #expect(sema.bindings.exprTypes[expr] == long)
                arities.append(function.params.count)
            } else if name == "kotlin.collections.listOf" {
                let type = try #require(sema.bindings.exprTypes[expr])
                guard case let .classType(list) = types.kind(of: type) else {
                    Issue.record("Expected List<Duration>")
                    continue
                }
                #expect(list.classSymbol == listID)
                #expect(list.args == [.invariant(duration)])
                #expect(binding.substitutedTypeArguments == [duration])
                lists += 1
            } else if name == "kotlin.OptIn.<init>" {
                optIns += 1
            }
        }
        #expect(getters.sorted() == expectedGetters.sorted())
        #expect(calls.sorted() == simpleCalls.keys.sorted())
        #expect(arities.sorted() == [2, 3, 4, 5])
        #expect(lists == 1)
        #expect(optIns == 1)
    }
}
