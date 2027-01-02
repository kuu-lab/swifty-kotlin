@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct UserRangeIteratorDispatchTests {
    private static let declarations = """
        package kotlin.ranges
        class Counter {
            var n: Int = 0
            operator fun hasNext(): Boolean = n < 3
            operator fun next(): Int { n += 1; return n * 10 }
        }
        open class IntRange {
            operator fun iterator(): Counter = Counter()
        }
        class Derived : IntRange()
        class LongRange
        operator fun LongRange.iterator(): Counter = Counter()
        """

    private static let calls = """
        fun direct(r: IntRange): Int {
            var total = 0
            for (directItem in r) total += directItem
            return total
        }
        fun inherited(r: Derived): Int {
            var total = 0
            for (inheritedItem in r) total += inheritedItem
            return total
        }
        fun extensionIterator(r: LongRange): Int {
            var total = 0
            for (extensionItem in r) total += extensionItem
            return total
        }
        fun makeRange(): IntRange = IntRange()
        fun factoryIteration(): Int {
            var total = 0
            for (factoryItem in makeRange()) {
                if (factoryItem == 10) continue
                total += factoryItem
                if (factoryItem == 20) break
            }
            return total
        }
        """

    @Test
    func sourceRangeNamesUseBoundUserIteration() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + Self.calls,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try checkDispatch(ctx)
    }

    @Test
    func importedRangeNamesUseBoundProjectIteration() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeIteratorProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeIteratorProject", inputs: [input],
                outputPath: library.path, emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.IntRange
            import kotlin.ranges.Derived
            import kotlin.ranges.LongRange
            import kotlin.ranges.iterator
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(
                inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkDispatch(ctx)
        }
    }

    @Test
    func rawSignedRangesKeepTheirRuntimeIteration() throws {
        let ctx = try kirContext(from: """
            fun directInt(): Int {
                var total = 0
                for (i in 1..3) total += i
                return total
            }
            fun signedLong(): Long {
                val r = 1L..3L
                var total = 0L
                for (i in r) total += i
                return total
            }
            fun signedChar(): Int {
                val r = 'a'..'c'
                var total = 0
                for (c in r) total += c - 'a'
                return total
            }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for name in ["directInt", "signedLong", "signedChar"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let calls = function.body.compactMap { instruction -> String? in
                guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
                return ctx.interner.resolve(callee)
            }
            if name == "directInt" {
                #expect(calls.contains("__kk_int_range_induction_le"))
                #expect(calls.contains("__kk_int_range_induction_add"))
                #expect(!calls.contains("__kk_range_first"))
                #expect(!calls.contains("__kk_range_last"))
            } else {
                #expect(calls.contains("__kk_range_for_in_iterator"))
                #expect(calls.contains("__kk_range_for_in_hasNext"))
                #expect(calls.contains("__kk_range_for_in_next"))
            }
        }
    }

    private func checkDispatch(_ ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, variable) in [("direct", "directItem"), ("inherited", "inheritedItem"),
                                 ("extensionIterator", "extensionItem"),
                                 ("factoryIteration", "factoryItem")] {
            let matches = sema.bindings.loopIterationBindings.filter { exprID, _ in
                if case let .forExpr(item, _, _, _, _)? = ast.arena.expr(exprID) {
                    return item == interner.intern(variable)
                }
                return false
            }
            let boundNames = sema.bindings.loopIterationBindings.keys.sorted { $0.rawValue < $1.rawValue }.compactMap { id -> String? in
                guard case let .forExpr(item, _, _, _, _)? = ast.arena.expr(id), let item else { return nil }
                return "\(id.rawValue):\(interner.resolve(item))"
            }
            try #require(matches.count == 1, "\(name) must have one bound iterator; actual bindings: \(boundNames)")
            let binding = try #require(matches.first?.value)
            let iterator = try #require(binding.iteratorCall?.chosenCallee)
            let expectedCalls = [iterator, binding.hasNextCall.chosenCallee, binding.nextCall.chosenCallee]
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let emittedCalls = function.body.compactMap { instruction -> SymbolID? in
                switch instruction {
                case let .call(symbol, _, _, _, _, _, _, _): return symbol
                case let .virtualCall(symbol, _, _, _, _, _, _, _): return symbol
                default: return nil
                }
            }
            for symbol in expectedCalls {
                #expect(emittedCalls.filter { $0 == symbol }.count == 1, "\(name)")
            }
            if name == "factoryIteration" {
                let factoryCalls = emittedCalls.filter {
                    sema.symbols.symbol($0).map { interner.resolve($0.name) == "makeRange" } ?? false
                }
                #expect(factoryCalls.count == 1)
            }
            #expect(!function.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ["__kk_range_first", "__kk_range_last", "__kk_range_step",
                        "__kk_range_for_in_iterator", "__kk_range_for_in_hasNext", "__kk_range_for_in_next",
                        "__kk_int_range_induction_le", "__kk_int_range_induction_add"]
                    .contains(interner.resolve(callee))
            }, "\(name)")
        }
    }
}
