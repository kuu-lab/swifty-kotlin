@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation
import RuntimeABI
import TestStdlibCache

@Suite
struct AbstractTimeSourceBindingTests {
    @Test
    func timeSourceNestedNominalsPreserveExistingIdentityAndSyntheticFlags() throws {
        for preexisting in [false, true] {
            let phase = DataFlowSemaPhase()
            let interner = StringInterner()
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let packageFQName = phase.ensurePackage(path: ["kotlin", "time"], symbols: symbols, interner: interner)
            let owner = phase.ensureInterfaceSymbol(
                named: "TimeSource", in: packageFQName, symbols: symbols, interner: interner
            )
            let ownerPath = packageFQName + [interner.intern("TimeSource")]
            let rows: [(name: String, kind: SymbolKind, flags: SymbolFlags)] = [
                ("WithComparableMarks", .interface, [.synthetic]),
                ("Monotonic", .object, [.synthetic, .static]),
            ]
            var ids: [SymbolID] = []
            if preexisting {
                for row in rows {
                    let name = interner.intern(row.name)
                    let id = symbols.define(
                        kind: row.kind, name: name, fqName: ownerPath + [name],
                        declSite: nil, visibility: .private, flags: []
                    )
                    symbols.setParentSymbol(owner, for: id)
                    ids.append(id)
                }
            }
            for _ in 0 ..< 2 {
                phase.registerSyntheticExperimentalTimeStubs(
                    symbols: symbols, types: types, interner: interner
                )
                var resolved: [SymbolID] = []
                for row in rows {
                    let path = ownerPath + [interner.intern(row.name)]
                    let candidates = symbols.lookupAll(fqName: path)
                    try #require(candidates.count == 1)
                    let id = try #require(candidates.first)
                    let info = try #require(symbols.symbol(id))
                    #expect(info.fqName == path)
                    #expect(info.kind == row.kind)
                    #expect(info.visibility == (preexisting ? .private : .public))
                    #expect(info.flags == (preexisting ? [] : row.flags))
                    #expect(symbols.parentSymbol(for: id) == owner)
                    resolved.append(id)
                }
                if ids.isEmpty {
                    ids = resolved
                }
                #expect(resolved == ids)
                #expect(symbols.directSupertypes(for: ids[0]) == [owner])
                #expect(symbols.directSupertypes(for: ids[1]) == [ids[0]])
                #expect(types.directNominalSupertypes(for: ids[0]) == [owner])
                #expect(types.directNominalSupertypes(for: ids[1]) == [ids[0]])
            }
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

extension AbstractTimeSourceBindingTests {
    @Test
    func syntheticMarkNowMembersKeepExplicitFlagsAndUpdateExistingLink() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        phase.registerSyntheticExperimentalTimeStubs(symbols: symbols, types: types, interner: interner)
        let prefix = ["kotlin", "time", "TimeSource"]
        let rows: [(owner: [String], result: String, flags: SymbolFlags)] = [
            (prefix, "TimeMark", [.synthetic]),
            (prefix + ["WithComparableMarks"], "ComparableTimeMark", [.synthetic, .abstractType, .overrideMember]),
            (prefix + ["Monotonic"], "ComparableTimeMark", [.synthetic]),
        ]
        var members: [SymbolID] = []
        var links: [String] = []
        for row in rows {
            let path = row.owner.map(interner.intern)
            let owner = try #require(symbols.lookup(fqName: path))
            let candidates = symbols.lookupAll(fqName: path + [interner.intern("markNow")])
            try #require(candidates.count == 1)
            let member = try #require(candidates.first)
            let info = try #require(symbols.symbol(member))
            let signature = try #require(symbols.functionSignature(for: member))
            let receiver = types.make(.classType(ClassType(
                classSymbol: owner, args: [], nullability: .nonNull
            )))
            let result = try #require(symbols.lookup(fqName: ["kotlin", "time", row.result].map(interner.intern)))
            #expect(info.visibility == .public)
            #expect(info.flags == row.flags)
            #expect(symbols.parentSymbol(for: member) == owner)
            #expect(signature.receiverType == receiver)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == types.make(.classType(ClassType(
                classSymbol: result, args: [], nullability: .nonNull
            ))))
            #expect(!signature.isSuspend)
            let link = try #require(symbols.externalLinkName(for: member))
            #expect(!link.isEmpty)
            members.append(member)
            links.append(link)
            symbols.setExternalLinkName("old_test_link", for: member)
        }
        symbols.insertFlags(.operatorFunction, for: members[1])
        phase.registerSyntheticExperimentalTimeStubs(symbols: symbols, types: types, interner: interner)
        for (index, row) in rows.enumerated() {
            let path = (row.owner + ["markNow"]).map(interner.intern)
            #expect(symbols.lookupAll(fqName: path) == [members[index]])
            #expect(symbols.externalLinkName(for: members[index]) == links[index])
            var expectedFlags = row.flags
            if index == 1 {
                expectedFlags.insert(.operatorFunction)
            }
            #expect(symbols.symbol(members[index])?.flags == expectedFlags)
        }
    }
}
