@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation
import RuntimeABI
import TestStdlibCache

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
            "kotlin.time.Duration.toString": (duration, [unit, int], string),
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
                if name == "kotlin.time.Duration.toString" {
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

@Suite
struct DurationDeclarationOwnershipTests {
    @Test func noStdlibDoesNotInventDurationOrItsCompanion() throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.Duration
        fun identity(value: Duration): Duration = value
        fun companion(): Duration.Companion = Duration.Companion
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
        let sema = try #require(ctx.sema)
        let owner = ["kotlin", "time", "Duration"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: owner).isEmpty)
        #expect(sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern("Companion")]).isEmpty)
    }

    @Test func sourceDurationOwnsItsCompanionAndLongRepresentation() throws {
        try checkActualDurationOwnership(mode: .source)
    }

    @Test func artifactDurationOwnsItsCompanionAndLongRepresentation() throws {
        try checkActualDurationOwnership(mode: .artifact)
    }

    private func checkActualDurationOwnership(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
        import kotlin.time.Duration
        import kotlin.time.Duration.Companion.ZERO as zeroDuration
        import kotlin.time.Duration.Companion.seconds
        fun companion(): Duration.Companion = Duration.Companion
        fun zero(): Duration = Duration.ZERO
        fun aliased(): Duration = zeroDuration
        fun seconds(value: Long): Duration = value.seconds
        fun box(value: Duration): Any = value
        """)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let owner = ["kotlin", "time", "Duration"].map(ctx.interner.intern)
        let companionPath = owner + [ctx.interner.intern("Companion")]
        // Imported metadata can also synthesize package-prefix symbols at a
        // nominal FQN. Those are not competing nominal declarations.
        let durations = symbols.lookupAll(fqName: owner).filter { symbols.symbol($0)?.kind != .package }
        let companions = symbols.lookupAll(fqName: companionPath).filter { symbols.symbol($0)?.kind != .package }
        try #require(durations.count == 1 && companions.count == 1)
        let duration = try #require(durations.first)
        let companion = try #require(companions.first)
        #expect(symbols.lookupNominal(fqName: owner) == duration)
        #expect(symbols.lookupNominal(fqName: companionPath) == companion)
        for declaration in [duration, companion] {
            #expect(symbols.isSourceBackedSymbol(declaration))
            switch mode {
            case .source:
                #expect(mode.matchesOrigin(of: declaration, in: ctx))
                #expect(!symbols.isSyntheticStubSymbol(declaration))
            case .artifact:
                // The importer marks materialized metadata records synthetic
                // because they have no source location. Require exact stdlib
                // metadata provenance rather than the source-only stub flag.
                #expect(symbols.isImportedStdlibSymbol(declaration))
                #expect(symbols.symbol(declaration)?.flags.contains(.importedLibrary) == true)
                #expect(symbols.symbol(declaration)?.declSite == nil)
            case .none:
                Issue.record("Duration ownership requires a declaration provider")
            }
        }
        #expect(symbols.symbol(duration)?.kind == .class)
        #expect(symbols.symbol(duration)?.flags.contains(.valueType) == true)
        #expect(symbols.valueClassUnderlyingType(for: duration) == sema.types.longType)
        #expect(symbols.symbol(companion)?.kind == .object)
        #expect(symbols.companionObjectSymbol(for: duration) == companion)
        #expect(symbols.parentSymbol(for: companion) == duration)
        let durationType = sema.types.make(.classType(ClassType(classSymbol: duration)))
        let companionType = sema.types.make(.classType(ClassType(classSymbol: companion)))
        for (name, expected) in [("companion", companionType), ("zero", durationType),
                                 ("aliased", durationType), ("seconds", durationType)] {
            let function = try #require(ctx.symbol(name))
            #expect(symbols.functionSignature(for: function)?.returnType == expected)
        }
        let box = try #require(ctx.symbol("box"))
        #expect(symbols.functionSignature(for: box)?.parameterTypes == [durationType])
    }
}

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

@Suite
struct DurationFactoryImportTests {
    private static let units = [
        "nanoseconds", "microseconds", "milliseconds", "seconds", "minutes", "hours", "days",
    ]
    private static let factories = units.flatMap { unit in
        ["1", "2L", "1.5"].map { "println(\($0).\(unit))" }
    }.joined(separator: "\n")

    @Test(arguments: ["", "import kotlin.time.*", "import kotlin.time.Duration"])
    func factoriesRequireCompanionImports(imports: String) throws {
        let ctx = try semaContext(from: "\(imports)\nfun main() {\n\(Self.factories)\n}", expecting: [.error(count: 21)], includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.count == 21, "Got: \(errors)")
        for unit in Self.units {
            #expect(errors.contains { $0.message.contains(unit) })
        }
    }

    @Test
    func explicitImportsResolveAllNumericFactories() throws {
        let imports = Self.units.map { "import kotlin.time.Duration.Companion.\($0)" }
            .joined(separator: "\n")
        let (sema, interner) = try SemaFixture(surface: "Duration factories", includeStdlib: true).make(
            source: "\(imports)\nfun main() {\n\(Self.factories)\n}"
        )
        let package = ["kotlin", "time"].map { interner.intern($0) }
        let companion = package + [interner.intern("Duration"), interner.intern("Companion")]
        for unit in Self.units {
            let name = interner.intern(unit)
            #expect(sema.symbols.lookupAll(fqName: package + [name]).isEmpty)
            let properties = sema.symbols.lookupAll(fqName: companion + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 3)
            let receivers = properties.compactMap { sema.symbols.extensionPropertyReceiverType(for: $0) }
            for receiver in [sema.types.intType, sema.types.longType, sema.types.doubleType] {
                #expect(receivers.contains(receiver))
            }
        }
    }

    @Test
    func aliasesAndCompanionReceiverScopesResolve() throws {
        _ = try SemaFixture(surface: "Duration companion scope", includeStdlib: true).make(source: """
        import kotlin.time.Duration
        import kotlin.time.Duration.Companion.seconds as sec

        fun main() {
            println(1.sec)
            println(2L.sec)
            println(1.5.sec)
            Duration.run { println(1.seconds); println(2L.minutes); println(1.5.hours) }
            with(Duration) { println(1.days); println(2L.microseconds); println(1.5.nanoseconds) }
        }
        """)
    }

    @Test
    func importsDoNotLeakToOtherNamesOrFiles() throws {
        let sources = [
            "import kotlin.time.Duration.Companion.seconds\nfun imported() = 1.seconds",
            "fun unimported() = 1.seconds",
            "import kotlin.time.Duration.Companion.seconds as sec\nfun original() = 1.seconds",
            "import kotlin.time.Duration.Companion.seconds\nfun otherUnit() = 1.minutes",
            "package kotlin.time\nfun samePackage() = 1.seconds",
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            #expect(diagnosticsForPath(paths[0], in: ctx).allSatisfy { $0.severity != .error })
            for path in paths.dropFirst() {
                #expect(diagnosticsForPath(path, in: ctx).contains { $0.severity == .error })
            }
        }
    }
}
