@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AbstractTimeSourceBindingTests {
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
