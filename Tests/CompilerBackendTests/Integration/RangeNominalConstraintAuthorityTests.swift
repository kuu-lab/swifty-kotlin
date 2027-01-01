@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeNominalConstraintAuthorityTests {
    private static let provider = """
        package kotlin.ranges
        interface ClosedRange<T>
        interface OpenEndRange<T>
        open class IntProgression : Iterable<Int>
        class IntRange : IntProgression(), ClosedRange<Int>, OpenEndRange<Int>
        open class LongProgression
        class LongRange : LongProgression()
        """

    private static let valid = """
        package client
        import kotlin.ranges.IntRange
        import kotlin.ranges.IntProgression
        import kotlin.ranges.LongRange
        import kotlin.ranges.LongProgression
        import kotlin.ranges.ClosedRange
        import kotlin.ranges.OpenEndRange
        fun a(): IntProgression = (3 downTo 1)
        fun b(): IntRange = (1..3)
        fun c(): IntProgression = (1..3)
        fun d(): LongProgression = (3L downTo 1L)
        fun typed(r: IntRange): IntProgression = r
        fun local(): IntProgression { val r: IntProgression = (3 downTo 1); return r }
        fun validBlock(): IntProgression { return 3 downTo 1 }
        val validGetter: IntProgression get() = 3 downTo 1
        val validTop: IntProgression = 3 downTo 1
        class GoodHolder { val item: IntProgression = 3 downTo 1 }
        fun validNested(): IntProgression { fun nested(): IntProgression = 3 downTo 1
            return nested()
        }
        fun validAnnotatedRangeSub(r:IntRange): IntProgression = r
        fun validNullable(): IntProgression? = 3 downTo 1
        fun validClosed(): ClosedRange<Int> = 1..3
        fun validOpen(): OpenEndRange<Int> = 1..<4
        fun validIterable(): Iterable<Int> = 3 downTo 1
        fun validLocalIterable(): Iterable<Int> { val r: Iterable<Int> = 3 downTo 1; return r }
        val validTopIterable: Iterable<Int> = 3 downTo 1
        fun typedClosed(r:IntRange): ClosedRange<Int> = r
        fun typedIterable(r:IntRange): Iterable<Int> = r
        fun makeMarked(): IntRange = 1..3
        fun asMarkedProgression(): IntProgression = makeMarked()
        fun asMarkedClosed(): ClosedRange<Int> = makeMarked()
        fun asMarkedOpen(): OpenEndRange<Int> = makeMarked()
        fun nullableMarked(): IntProgression? = makeMarked()
        """

    private static let invalid = """
        package client
        import kotlin.ranges.IntRange
        import kotlin.ranges.IntProgression
        import kotlin.ranges.LongRange
        import kotlin.ranges.LongProgression
        import kotlin.ranges.ClosedRange
        import kotlin.ranges.OpenEndRange
        fun a(): IntRange = (3 downTo 1)
        fun b(): LongRange = (3L downTo 1L)
        fun local(): IntRange { val r: IntRange = (3 downTo 1); return r }
        val top: IntRange = (3 downTo 1)
        class Holder { val item: IntRange = (3 downTo 1) }
        fun block(): IntRange { return 3 downTo 1 }
        val getter: IntRange get() = 3 downTo 1
        fun outer(): IntRange { fun nested(): IntRange = 3 downTo 1
            return nested()
        }
        fun invalidClosed(): ClosedRange<Int> = 3 downTo 1
        fun invalidOpen(): OpenEndRange<Int> = 3 downTo 1
        """

    @Test(arguments: [false, true])
    func actualNominalProgressionMustSatisfyOrdinarySubtypeConstraints(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("NominalRangeOwners.kklib")
        let providerPath = "/virtual/range-constraint-owner.kt"
        let consumerPath = "/virtual/range-constraint-client.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(
                inputs: [providerPath], moduleName: "NominalRangeOwners", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data(Self.provider.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        }
        func context(_ source: String) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [consumerPath] : [providerPath, consumerPath],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(Self.provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: consumerPath, contents: Data(source.utf8))
            return ctx
        }
        func isConsumer(_ range: SourceRange, in ctx: CompilationContext) -> Bool {
            ctx.sourceManager.path(of: range.start.file) == consumerPath
        }
        func rangeOwner(_ name: String, in ctx: CompilationContext) throws -> SymbolID {
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(
                fqName: ["kotlin", "ranges", name].map(ctx.interner.intern)
            ))
            let symbol = try #require(sema.symbols.symbol(owner))
            #expect(symbol.kind == (["ClosedRange", "OpenEndRange"].contains(name) ? .interface : .class))
            #expect(sema.symbols.isSourceBackedSymbol(owner))
            #expect(symbol.flags.contains(.importedLibrary) == imported)
            #expect(!sema.symbols.isImportedStdlibSymbol(owner))
            if !imported {
                let file = try #require(sema.symbols.sourceFileID(for: owner) ?? symbol.declSite?.start.file)
                #expect(ctx.sourceManager.origin(of: file) == .user)
            }
            return owner
        }

        let invalid = context(Self.invalid)
        try CompilerTestSupport.runSema(invalid)
        let sema = try #require(invalid.sema)
        let ast = try #require(invalid.ast)
        let intProgression = try rangeOwner("IntProgression", in: invalid)
        let longProgression = try rangeOwner("LongProgression", in: invalid)
        let intRange = try rangeOwner("IntRange", in: invalid)
        let longRange = try rangeOwner("LongRange", in: invalid)
        let closedRange = try rangeOwner("ClosedRange", in: invalid)
        let openEndRange = try rangeOwner("OpenEndRange", in: invalid)
        #expect(!sema.types.isNominalSubtypeSymbol(intProgression, of: intRange))
        #expect(!sema.types.isNominalSubtypeSymbol(longProgression, of: longRange))
        #expect(!sema.types.isNominalSubtypeSymbol(intProgression, of: closedRange))
        #expect(!sema.types.isNominalSubtypeSymbol(intProgression, of: openEndRange))
        var expectedDiagnostics: [SourceRange: String] = [:]
        for decl in ast.arena.decls {
            switch decl {
            case let .funDecl(function) where isConsumer(function.range, in: invalid):
                if ["a", "b", "invalidClosed", "invalidOpen"].contains(invalid.interner.resolve(function.name)) {
                    expectedDiagnostics[function.range] = "KSWIFTK-SEMA-0469"
                }
            case let .propertyDecl(property) where isConsumer(property.range, in: invalid):
                switch invalid.interner.resolve(property.name) {
                case "top", "item":
                    expectedDiagnostics[property.range] = "KSWIFTK-SEMA-0468"
                case "getter":
                    let getter = try #require(property.getter)
                    expectedDiagnostics[getter.range] = "KSWIFTK-SEMA-0469"
                default:
                    break
                }
            default:
                break
            }
        }
        var invalidOwners: [SymbolID] = []
        for (i, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(i))
            guard let range = ast.arena.exprRange(id), isConsumer(range, in: invalid) else { continue }
            switch expression {
            case .binary(.downTo, _, _, _):
                let type = try #require(sema.bindings.exprType(for: id))
                guard case let .classType(actual) = sema.types.kind(of: type) else {
                    Issue.record("Expected the actual nominal progression type")
                    continue
                }
                invalidOwners.append(actual.classSymbol)
                #expect(sema.bindings.isRangeExpr(id))
            case let .localDecl(name, _, _, _, _, _, localRange) where invalid.interner.resolve(name) == "r":
                expectedDiagnostics[localRange] = "KSWIFTK-SEMA-0468"
            case let .returnExpr(value?, _, returnRange):
                if case .binary(.downTo, _, _, _) = ast.arena.expr(value) {
                    expectedDiagnostics[returnRange] = "KSWIFTK-SEMA-0469"
                }
            case let .localFunDecl(name, _, _, _, _, _, localRange, _, _) where invalid.interner.resolve(name) == "nested":
                expectedDiagnostics[localRange] = "KSWIFTK-SEMA-0469"
            default:
                break
            }
        }
        #expect(invalidOwners.count == 10)
        #expect(invalidOwners.filter { $0 == intProgression }.count == 9)
        #expect(invalidOwners.filter { $0 == longProgression }.count == 1)
        let errors = invalid.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(expectedDiagnostics.count == 10)
        #expect(errors.count == expectedDiagnostics.count)
        for error in errors {
            let range = try #require(error.primaryRange)
            #expect(expectedDiagnostics.removeValue(forKey: range) == error.code)
        }
        #expect(expectedDiagnostics.isEmpty)

        let valid = context(Self.valid)
        try CompilerTestSupport.runSema(valid)
        try #require(!valid.diagnostics.hasError, "\(valid.diagnostics.diagnostics)")
        let validSema = try #require(valid.sema)
        let validAST = try #require(valid.ast)
        let validIntProgression = try rangeOwner("IntProgression", in: valid)
        let validLongProgression = try rangeOwner("LongProgression", in: valid)
        let validIntRange = try rangeOwner("IntRange", in: valid)
        let validClosedRange = try rangeOwner("ClosedRange", in: valid)
        let validOpenEndRange = try rangeOwner("OpenEndRange", in: valid)
        let iterable = try #require(validSema.symbols.lookupNominal(
            fqName: ["kotlin", "collections", "Iterable"].map(valid.interner.intern)
        ))
        #expect(validSema.types.isNominalSubtypeSymbol(validIntRange, of: validIntProgression))
        #expect(validSema.types.isNominalSubtypeSymbol(validIntRange, of: validClosedRange))
        #expect(validSema.types.isNominalSubtypeSymbol(validIntRange, of: validOpenEndRange))
        #expect(validSema.types.isNominalSubtypeSymbol(validIntProgression, of: iterable))
        let types = validSema.types
        let intRangeType = types.make(.classType(ClassType(classSymbol: validIntRange, args: [], nullability: .nonNull)))
        let intProgressionType = types.make(.classType(ClassType(classSymbol: validIntProgression, args: [], nullability: .nonNull)))
        for (owner, actual) in [(validClosedRange, intRangeType), (validOpenEndRange, intRangeType), (iterable, intProgressionType)] {
            let expected = types.make(.classType(ClassType(
                classSymbol: owner, args: [.invariant(types.intType)], nullability: .nonNull
            )))
            #expect(types.isSubtype(actual, expected))
        }
        let factory = try #require(validSema.symbols.lookup(fqName: ["client", "makeMarked"].map(valid.interner.intern)))
        var scalarCount = 0
        var nominalCount = 0
        var markedCallCount = 0
        for (i, expression) in validAST.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(i))
            guard let range = validAST.arena.exprRange(id), isConsumer(range, in: valid) else { continue }
            switch expression {
            case .binary(.rangeTo, _, _, _), .binary(.rangeUntil, _, _, _):
                #expect(validSema.bindings.exprType(for: id) == validSema.types.intType)
                #expect(validSema.bindings.isRangeExpr(id))
                scalarCount += 1
            case .binary(.downTo, _, _, _):
                let type = try #require(validSema.bindings.exprType(for: id))
                guard case let .classType(actual) = validSema.types.kind(of: type) else {
                    Issue.record("Expected the actual nominal progression type")
                    continue
                }
                #expect([validIntProgression, validLongProgression].contains(actual.classSymbol))
                #expect(validSema.bindings.isRangeExpr(id))
                nominalCount += 1
            case .call:
                guard validSema.bindings.callBinding(for: id)?.chosenCallee == factory else { continue }
                let type = try #require(validSema.bindings.exprType(for: id))
                guard case let .classType(actual) = validSema.types.kind(of: type) else {
                    Issue.record("Expected the actual marked IntRange result type")
                    continue
                }
                #expect(actual.classSymbol == validIntRange)
                #expect(validSema.bindings.isRangeExpr(id))
                markedCallCount += 1
            default:
                break
            }
        }
        #expect(scalarCount == 5)
        #expect(nominalCount == 12)
        #expect(markedCallCount == 4)

        let argument = context("""
            package client
            import kotlin.ranges.IntRange
            import kotlin.ranges.IntProgression
            fun accept(r: IntRange): Int = 1
            fun wrong(): Int = accept(3 downTo 1)
            """)
        try CompilerTestSupport.runSema(argument)
        #expect(argument.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code)
            == ["KSWIFTK-SEMA-0473"])
    }
}
