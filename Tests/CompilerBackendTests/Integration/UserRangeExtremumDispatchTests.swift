@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct UserRangeExtremumDispatchTests {
    private static let declarations = """
        package kotlin.ranges
        open class IntRange {
            open fun first(): Int = 10
            open fun last(): Int = 20
        }
        open class Mid : IntRange()
        class Child : Mid() {
            override fun first(): Int = 11
            override fun last(): Int = 21
        }
        class LongRange {
            fun first(): Long = 15L
            fun last(): Long = 25L
        }
        class CharRange
        """

    private static let calls = """
        fun firstDirect(r: IntRange): Int = r.first()
        fun lastDirect(r: IntRange): Int = r.last()
        fun firstInherited(r: Mid): Int = r.first()
        fun lastInherited(r: Mid): Int = r.last()
        fun firstSafe(r: IntRange?): Int? = r?.first()
        fun lastSafe(r: Mid?): Int? = r?.last()
        fun firstFinal(r: LongRange): Long = r.first()
        fun lastFinal(r: LongRange): Long = r.last()
        """

    @Test
    func sourceExtremaHonorSelectedOrdinaryMember() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + Self.calls,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try checkDispatch(ctx)
    }

    @Test
    func projectExtremaHonorSelectedOrdinaryMember() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeExtremumProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeExtremumProject", inputs: [input],
                outputPath: library.path, emit: .library, target: CompilerTestSupport.defaultTargetTriple(),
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
            import kotlin.ranges.Mid
            import kotlin.ranges.LongRange
            import kotlin.ranges.CharRange
            fun CharRange.first(): Char = 'x'
            fun lexicalExtremum(r: CharRange): Char = r.first()
            fun lexicalSafe(r: CharRange?): Char? = r?.first()
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(
                inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkDispatch(ctx)
            let sema = try #require(ctx.sema)
            let interner = ctx.interner
            let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["client", "first"].map(interner.intern)))
            let functions = findAllKIRFunctions(in: try #require(ctx.kir))
            for name in ["lexicalExtremum", "lexicalSafe"] {
                let function = try #require(functions.first { interner.resolve($0.name) == name })
                #expect(function.body.contains {
                    guard case let .call(symbol, _, arguments, _, _, _, _, _) = $0 else { return false }
                    return symbol == extensionSymbol && arguments.count == 1
                }, "\(name)")
                #expect(!function.body.contains {
                    guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                    return interner.resolve(callee).hasSuffix("_orThrow")
                }, "\(name)")
            }
        }
    }

    @Test
    func bootstrapRangeExtremaRetainThrowingCarrierRoute() throws {
        let ctx = try kirContext(from: """
            fun intFirst(): Int = (1..3).first()
            fun intLast(): Int = (1..3).last()
            fun longFirst(): Long = (1L..3L).first()
            fun longLast(): Long = (1L..3L).last()
            fun charFirst(): Char = ('a'..'c').first()
            fun charLast(): Char = ('a'..'c').last()
            fun progressFirst(): Int = (1..5 step 2).first()
            fun progressLast(): Int = (1..5 step 2).last()
            fun emptyFirst(): Int = (3..1).first()
            fun emptyLast(): Int = (3..1).last()
            fun uintFirst(): UInt = (1u..3u).first()
            fun uintLast(): UInt = (1u..3u).last()
            fun ulongFirst(): ULong = (1uL..3uL).first()
            fun ulongLast(): ULong = (1uL..3uL).last()
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let interner = ctx.interner
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for name in ["int", "long", "char", "progress", "empty", "uint", "ulong"] {
            for side in ["First", "Last"] {
                let function = try #require(functions.first { interner.resolve($0.name) == name + side })
                let rangePrefix = name == "uint" || name == "ulong" ? name + "_range_" : "range_"
                let calleeName = "__kk_" + rangePrefix + side.lowercased() + "_orThrow"
                #expect(function.body.contains {
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = $0
                    else { return false }
                    return symbol == nil && interner.resolve(callee) == calleeName
                        && arguments.count == 1 && canThrow
                }, "\(name + side)")
            }
        }
    }

    private func checkDispatch(_ ctx: CompilationContext) throws {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        let prefix = ["kotlin", "ranges"].map(interner.intern)
        for (name, ownerName, memberName, virtual) in [
            ("firstDirect", "IntRange", "first", true),
            ("lastDirect", "IntRange", "last", true),
            ("firstInherited", "IntRange", "first", true),
            ("lastInherited", "IntRange", "last", true),
            ("firstSafe", "IntRange", "first", true),
            ("lastSafe", "IntRange", "last", true),
            ("firstFinal", "LongRange", "first", false),
            ("lastFinal", "LongRange", "last", false),
        ] {
            let owner = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern(ownerName)]))
            let member = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern(ownerName), interner.intern(memberName)]))
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == member })
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.enumerated().filter { _, instruction in
                if virtual {
                    guard case let .virtualCall(symbol, _, _, arguments, _, _, _, dispatch) = instruction,
                          let slot = sema.symbols.nominalLayout(for: owner)?.vtableSlots[member]
                    else { return false }
                    return symbol == member && arguments.isEmpty && dispatch == .vtable(slot: slot)
                }
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction
                else { return false }
                return symbol == member && arguments.count == 1
            }
            #expect(calls.count == 1, "\(name)")
            #expect(!function.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                let spelling = interner.resolve(callee)
                return spelling.hasPrefix("__kk_") && spelling.hasSuffix("_orThrow")
            }, "\(name)")
            if name.hasSuffix("Safe") {
                let branch = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                if let call = calls.first { #expect(branch < call.offset) }
            }
        }
    }
}
