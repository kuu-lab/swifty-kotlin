@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AbstractTimeSourceBindingTests {
    @Test
    func timeDeclarationsRequireTheStandardLibrary() throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.TimeSource
        fun now() = TimeSource.Monotonic.markNow()
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
        let sema = try #require(ctx.sema)
        for name in [
            "Clock", "Clock.Companion", "Clock.System", "TimeMark", "ComparableTimeMark",
            "TimeSource", "TimeSource.WithComparableMarks", "TimeSource.Monotonic",
            "TimeSource.Monotonic.ValueTimeMark", "TimeSource.markNow", "asClock",
        ] {
            let path = "kotlin.time.\(name)".split(separator: ".").map { ctx.interner.intern(String($0)) }
            #expect(sema.symbols.lookupAll(fqName: path).isEmpty)
        }
    }

    @Test(arguments: NativeStdlibOwnershipMode.sourceBackedCases)
    func nestedTimeSourcesKeepTheirDeclaredMarkTypes(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
        import kotlin.time.*

        fun companion(): Clock.Companion = Clock.Companion
        fun mark(source: TimeSource): TimeMark = source.markNow()
        fun comparable(source: TimeSource.WithComparableMarks): ComparableTimeMark = source.markNow()
        fun exact(): TimeSource.Monotonic.ValueTimeMark = TimeSource.Monotonic.markNow()
        """)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        func checkOrigin(_ id: SymbolID) {
            if mode == .artifact {
                #expect(symbols.isImportedStdlibSymbol(id))
                #expect(symbols.isSourceBackedSymbol(id))
            } else {
                #expect(mode.matchesOrigin(of: id, in: ctx))
            }
        }
        func declaration(_ name: String) throws -> SymbolID {
            let path = "kotlin.time.\(name)".split(separator: ".").map { ctx.interner.intern(String($0)) }
            let ids = symbols.lookupAll(fqName: path).filter { symbols.symbol($0)?.kind != .package }
            try #require(ids.count == 1, "\(name)")
            let id = try #require(ids.first)
            checkOrigin(id)
            return id
        }
        let clock = try declaration("Clock")
        let companion = try declaration("Clock.Companion")
        #expect(symbols.companionObjectSymbol(for: clock) == companion)
        #expect(symbols.parentSymbol(for: companion) == clock)
        let source = try declaration("TimeSource")
        let comparable = try declaration("TimeSource.WithComparableMarks")
        let monotonic = try declaration("TimeSource.Monotonic")
        #expect(symbols.symbol(comparable)?.kind == .interface)
        #expect(symbols.symbol(monotonic)?.kind == .object)
        for (child, parent) in [(comparable, source), (monotonic, comparable)] {
            #expect(symbols.parentSymbol(for: child) == source)
            #expect(symbols.directSupertypes(for: child).contains(parent))
            #expect(sema.types.directNominalSupertypes(for: child).contains(parent))
        }
        for (owner, result) in [
            (source, "TimeMark"), (comparable, "ComparableTimeMark"),
            (monotonic, "TimeSource.Monotonic.ValueTimeMark"),
        ] {
            let info = try #require(symbols.symbol(owner))
            let members = symbols.lookupAll(fqName: info.fqName + [ctx.interner.intern("markNow")])
            try #require(members.count == 1)
            let member = try #require(members.first)
            checkOrigin(member)
            if owner == monotonic {
                #expect(!symbols.isSyntheticStubSymbol(member))
            }
            #expect(symbols.parentSymbol(for: member) == owner)
            let signature = try #require(symbols.functionSignature(for: member))
            let type = try declaration(result)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.make(.classType(ClassType(
                classSymbol: type, args: [], nullability: .nonNull
            ))))
        }
    }

    @Test
    func inheritedUnitAndMarkBindings() throws {
        let source = """
        @file:Suppress("DEPRECATION", "DEPRECATION_ERROR")

        import kotlin.time.AbstractDoubleTimeSource
        import kotlin.time.ComparableTimeMark
        import kotlin.time.Duration
        import kotlin.time.DurationUnit
        import kotlin.time.ExperimentalTime
        import kotlin.time.AbstractLongTimeSource

        @OptIn(ExperimentalTime::class)
        abstract class AbstractProbe : AbstractDoubleTimeSource(DurationUnit.MILLISECONDS)

        // KUU-1597 Sema owner: pin AbstractDoubleTimeSource override, inherited unit, and mark types.
        @OptIn(ExperimentalTime::class)
        private class DoubleProbe : AbstractDoubleTimeSource(DurationUnit.MILLISECONDS) {
            override fun read(): Double = 12.5

            fun sourceUnit(): DurationUnit = unit
        }

        @OptIn(ExperimentalTime::class)
        fun doubleSource() {
            val probe = DoubleProbe()
            val sourceUnit: DurationUnit = probe.sourceUnit()
            val mark: ComparableTimeMark = probe.markNow()
            val elapsed: Duration = mark.elapsedNow()
            val wholeMilliseconds: Long = elapsed.inWholeMilliseconds
        }

        // KUU-1597 Sema owner: pin AbstractLongTimeSource override, inherited unit, and mark types.
        @OptIn(ExperimentalTime::class)
        private class LongProbe : AbstractLongTimeSource(DurationUnit.MILLISECONDS) {
            override fun read(): Long = 12L

            fun sourceUnit(): DurationUnit = unit
        }

        @OptIn(ExperimentalTime::class)
        fun longSource() {
            val probe = LongProbe()
            val sourceUnit: DurationUnit = probe.sourceUnit()
            val mark: ComparableTimeMark = probe.markNow()
            val elapsed: Duration = mark.elapsedNow()
            val wholeMilliseconds: Long = elapsed.inWholeMilliseconds
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        func classType(_ name: String) throws -> TypeID {
            let id = try #require(ctx.symbol(name))
            return sema.types.make(.classType(ClassType(classSymbol: id, args: [], nullability: .nonNull)))
        }
        let durationUnit = try classType("kotlin.time.DurationUnit")
        let duration = try classType("kotlin.time.Duration")
        let comparableMark = try classType("kotlin.time.ComparableTimeMark")
        let abstractProbe = try #require(ctx.symbol("AbstractProbe"))
        let abstractInfo = try #require(sema.symbols.symbol(abstractProbe))
        #expect(abstractInfo.visibility == .public)
        #expect(abstractInfo.flags.contains(.abstractType))
        #expect(abstractInfo.flags.contains(.openType))
        var calls: [String: (TypeID, Int)] = [
            "kotlin.time.TimeMark.elapsedNow": (duration, 2),
            "kotlin.time.inWholeMilliseconds.$get": (sema.types.longType, 2),
        ]
        var refs: [String: (TypeID, Int)] = [
            "kotlin.time.DurationUnit.MILLISECONDS": (durationUnit, 3)
        ]
        for (name, owner) in [("DoubleProbe", "AbstractDoubleTimeSource"), ("LongProbe", "AbstractLongTimeSource")] {
            let probe = try classType(name)
            let id = try #require(ctx.symbol(name))
            let info = try #require(sema.symbols.symbol(id))
            #expect(info.visibility == .private)
            calls[name + ".<init>"] = (probe, 1)
            calls[name + ".sourceUnit"] = (durationUnit, 1)
            calls["kotlin.time." + owner + ".markNow"] = (comparableMark, 1)
            refs["kotlin.time." + owner + ".unit"] = (durationUnit, 1)
        }
        var actualCalls: [String: Int] = [:]
        var actualRefs: [String: Int] = [:]
        var optIns = 0
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(expr),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            if let binding = sema.bindings.callBinding(for: expr),
               let symbol = sema.symbols.symbol(binding.chosenCallee) {
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                if let (type, _) = calls[name] {
                    #expect(sema.bindings.exprTypes[expr] == type)
                    actualCalls[name, default: 0] += 1
                }
                if name == "kotlin.OptIn.<init>" {
                    optIns += 1
                }
            }
            if let id = sema.bindings.identifierSymbol(for: expr),
               let symbol = sema.symbols.symbol(id) {
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                if let (type, _) = refs[name] {
                    #expect(sema.bindings.exprTypes[expr] == type)
                    actualRefs[name, default: 0] += 1
                }
            }
        }
        #expect(actualCalls == calls.mapValues { $0.1 })
        #expect(actualRefs == refs.mapValues { $0.1 })
        #expect(optIns == 5)
    }
}

@Suite
struct TimedValueBindingTests {
    @Test
    func genericConstructionDataMembersAndMeasurementReceiver() throws {
        let sources = [
            """
            package golden.sema

            import kotlin.time.Duration.Companion.seconds
            import kotlin.time.TimedValue

            fun exerciseTimedValueMembers(): TimedValue<String> {
                val tv = TimedValue("hello", 5.seconds)
                val (v, d) = tv
                val copied = tv.copy()
                val valueChanged = tv.copy(value = "world")
                val durationChanged = tv.copy(duration = 10.seconds)
                val bothChanged = tv.copy("changed", 1.seconds)

                println(tv.value)
                println(tv.duration)
                println(tv.component1())
                println(tv.component2())
                println(tv.toString())
                println(v)
                println(d)
                println(tv.equals(copied))
                println(copied == tv)
                println(copied.hashCode() == tv.hashCode())
                println(valueChanged)
                println(valueChanged == tv)
                println(durationChanged)
                return bothChanged
            }
            """,
            """
            import kotlin.time.Duration.Companion.seconds
            import kotlin.time.TimedValue

            // KUU-1597 Golden-only owner: pin nullable and inferred TimedValue type arguments. The diff's two non-null booleans duplicate construction already executed by stdlib_kotlin_time_Monotonic_n.kt and stdlib_kotlin_time_n_n.kt.
            fun main() {
                val nullable: TimedValue<String?> = TimedValue(null, 1.seconds)
                val inferred: TimedValue<String> = TimedValue("value", 1.seconds)
            }
            """,
            """
            import kotlin.time.Duration
            import kotlin.time.ExperimentalTime
            import kotlin.time.TimedValue
            import kotlin.time.TimeSource
            import kotlin.time.measureTime
            import kotlin.time.measureTimedValue

            @OptIn(ExperimentalTime::class)
            fun measureTimeReceiver(source: TimeSource): Duration =
                source.measureTime { }

            @OptIn(ExperimentalTime::class)
            fun measureTimedValueReceiver(source: TimeSource): TimedValue<String> =
                source.measureTimedValue { "value" }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let types = sema.types
        let timedID = try #require(ctx.symbol("kotlin.time.TimedValue"))
        let durationID = try #require(ctx.symbol("kotlin.time.Duration"))
        let sourceID = try #require(ctx.symbol("kotlin.time.TimeSource"))
        let duration = types.make(.classType(ClassType(classSymbol: durationID, args: [], nullability: .nonNull)))
        let timeSource = types.make(.classType(ClassType(classSymbol: sourceID, args: [], nullability: .nonNull)))
        let string = types.stringType
        let nullableString = types.makeNullable(string)
        let timed = types.make(.classType(ClassType(classSymbol: timedID, args: [.invariant(string)], nullability: .nonNull)))
        let nullableTimed = types.make(.classType(ClassType(classSymbol: timedID, args: [.invariant(nullableString)], nullability: .nonNull)))
        let prefix = "kotlin.time.TimedValue."
        let expectedMembers: [String: (TypeID, Int)] = [
            "copy": (timed, 4), "component1": (string, 1), "component2": (duration, 1),
            "toString": (string, 1), "equals": (types.booleanType, 3), "hashCode": (types.intType, 2),
        ]
        var members: [String: Int] = [:]
        var constructorTypes: [TypeID: Int] = [:]
        var measurementCalls = Set<String>()
        var propertyRefs = Set<String>()
        var destructured = Set<String>()
        var optIns = 0
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(expr),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            if let binding = sema.bindings.callBinding(for: expr),
               let symbol = sema.symbols.symbol(binding.chosenCallee),
               let signature = sema.symbols.functionSignature(for: binding.chosenCallee) {
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                if name == prefix + "<init>" {
                    let result = try #require(sema.bindings.exprTypes[expr])
                    #expect(result == timed || result == nullableTimed)
                    #expect(binding.substitutedTypeArguments == [result == timed ? string : nullableString])
                    #expect(signature.parameterTypes.count == 2)
                    #expect(signature.parameterTypes.last == duration)
                    constructorTypes[result, default: 0] += 1
                } else if name.hasPrefix(prefix), let (result, _) = expectedMembers[String(name.dropFirst(prefix.count))] {
                    let member = String(name.dropFirst(prefix.count))
                    #expect(sema.bindings.exprTypes[expr] == result)
                    #expect(binding.substitutedTypeArguments == [string])
                    if member == "copy" {
                        #expect(signature.valueParameterHasDefaultValues == [true, true])
                        #expect(signature.parameterTypes.last == duration)
                    }
                    if member == "equals" {
                        #expect(signature.parameterTypes == [types.makeNullable(types.anyType)])
                    }
                    members[member, default: 0] += 1
                } else if name == "kotlin.time.measureTime" || name == "kotlin.time.measureTimedValue" {
                    #expect(signature.receiverType == timeSource)
                    let parameter = try #require(signature.parameterTypes.first)
                    guard case let .functionType(callback) = types.kind(of: parameter) else {
                        Issue.record("Expected measurement callback")
                        continue
                    }
                    #expect(callback.params.isEmpty)
                    if name == "kotlin.time.measureTime" {
                        #expect(callback.returnType == types.unitType)
                        #expect(sema.bindings.exprTypes[expr] == duration)
                    } else {
                        #expect(binding.substitutedTypeArguments == [string])
                        #expect(sema.bindings.exprTypes[expr] == timed)
                    }
                    measurementCalls.insert(name)
                } else if name == "kotlin.OptIn.<init>" {
                    optIns += 1
                }
            }
            if let id = sema.bindings.identifierSymbol(for: expr),
               let symbol = sema.symbols.symbol(id) {
                let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
                if name == prefix + "value" || name == prefix + "duration" {
                    #expect(sema.bindings.exprTypes[expr] == (name.hasSuffix(".value") ? string : duration))
                    propertyRefs.insert(name)
                } else if name.hasPrefix("__destructuring_") {
                    let member = ctx.interner.resolve(symbol.name)
                    if member == "v" || member == "d" {
                        #expect(sema.bindings.exprTypes[expr] == (member == "v" ? string : duration))
                        destructured.insert(member)
                    }
                }
            }
        }
        #expect(constructorTypes == [timed: 2, nullableTimed: 1])
        #expect(members == expectedMembers.mapValues { $0.1 })
        #expect(measurementCalls == ["kotlin.time.measureTime", "kotlin.time.measureTimedValue"])
        #expect(propertyRefs == [prefix + "value", prefix + "duration"])
        #expect(destructured == ["v", "d"])
        #expect(optIns == 2)
    }
}

@Suite
struct AbstractDoubleTimeSourceConstructorTests {
    @Test
    func constructorMatchesKotlin2310VisibilityAndSignature() throws {
        let source = """
        @file:Suppress("DEPRECATION", "DEPRECATION_ERROR")

        import kotlin.time.AbstractDoubleTimeSource
        import kotlin.time.DurationUnit
        import kotlin.time.ExperimentalTime

        @OptIn(ExperimentalTime::class)
        abstract class Probe : AbstractDoubleTimeSource(DurationUnit.MILLISECONDS)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let kotlinTime = ["kotlin", "time"].map { ctx.interner.intern($0) }
        let ownerSymbol = try #require(sema.symbols.lookup(fqName: kotlinTime + [
            ctx.interner.intern("AbstractDoubleTimeSource"),
        ]))
        let ownerType = sema.types.make(.classType(ClassType(
            classSymbol: ownerSymbol,
            args: [],
            nullability: .nonNull
        )))
        let durationUnitSymbol = try #require(sema.symbols.lookup(fqName: kotlinTime + [
            ctx.interner.intern("DurationUnit"),
        ]))
        let durationUnitType = sema.types.make(.classType(ClassType(
            classSymbol: durationUnitSymbol,
            args: [],
            nullability: .nonNull
        )))
        let constructorSymbol = try #require(sema.symbols.lookupAll(
            fqName: kotlinTime + [
                ctx.interner.intern("AbstractDoubleTimeSource"),
                ctx.interner.intern("<init>"),
            ]
        ).first { sema.symbols.symbol($0)?.kind == .constructor })
        let constructorInfo = try #require(sema.symbols.symbol(constructorSymbol))
        #expect(constructorInfo.visibility == .public)

        let signature = try #require(sema.symbols.functionSignature(for: constructorSymbol))
        #expect(signature.receiverType == ownerType)
        #expect(signature.parameterTypes == [durationUnitType])
        #expect(signature.returnType == ownerType)
        // TimeSources.kt supplies these concrete/abstract library types. The
        // ordinary declarations, rather than invented shells, own their hierarchy.
        let comparableMarksName = ["kotlin", "time", "TimeSource", "WithComparableMarks"].map(ctx.interner.intern)
        let comparableMarks = try #require(sema.symbols.lookup(fqName: comparableMarksName))
        let longSource = try #require(sema.symbols.lookup(fqName: kotlinTime + [ctx.interner.intern("AbstractLongTimeSource")]))
        let testSource = try #require(sema.symbols.lookup(fqName: kotlinTime + [ctx.interner.intern("TestTimeSource")]))
        for (nominal, parent) in [(ownerSymbol, comparableMarks), (longSource, comparableMarks), (testSource, longSource)] {
            #expect(sema.symbols.isSourceBackedSymbol(nominal))
            #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            #expect(sema.symbols.directSupertypes(for: nominal).contains(parent))
        }
    }

    @Test
    func noStdlibDoesNotInventConcreteTimeSources() throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.AbstractDoubleTimeSource
        import kotlin.time.AbstractLongTimeSource
        import kotlin.time.TestTimeSource

        fun probe(a: AbstractDoubleTimeSource, b: AbstractLongTimeSource, c: TestTimeSource) {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for name in ["AbstractDoubleTimeSource", "AbstractLongTimeSource", "TestTimeSource"] {
            #expect(sema.symbols.lookupAll(fqName: ["kotlin", "time", name].map(ctx.interner.intern)).isEmpty)
        }
    }
}
