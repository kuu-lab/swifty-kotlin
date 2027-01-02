@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct UserRangeConcreteDispatchTests {
    private static let declarations = """
        package kotlin.ranges
        open class IntRange {
            open fun answer(): Int = 1
        }
        class Child : IntRange() {
            override fun answer(): Int = 2
        }
        open class Mid : IntRange()
        class Leaf : Mid() {
            override fun answer(): Int = 3
        }
        open class Plain {
            open fun answer(): Int = 3
        }
        class PlainChild : Plain() {
            override fun answer(): Int = 4
        }
        """

    private static let calls = """
        fun direct(r: IntRange): Int = r.answer()
        fun safe(r: IntRange?): Int? = r?.answer()
        fun concrete(r: Child): Int = r.answer()
        fun inherited(r: Mid): Int = r.answer()
        fun inheritedSafe(r: Mid?): Int? = r?.answer()
        fun plain(r: Plain): Int = r.answer()
        fun plainSafe(r: Plain?): Int? = r?.answer()
        """

    @Test
    func userOwnedOpenRangeClassKeepsOrdinaryVtableDispatch() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + Self.calls,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try checkDispatch(ctx, imported: false)
    }

    @Test
    func projectArtifactImportsKeepUserOwnedOpenRangeClassDispatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeClassProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeClassProject", inputs: [input],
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
            import kotlin.ranges.Child
            import kotlin.ranges.Mid
            import kotlin.ranges.Plain
            """ + "\n" + Self.calls) { input in
            let ctx = makeCompilationContext(
                inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try checkDispatch(ctx, imported: true)
        }
    }

    private func checkDispatch(_ ctx: CompilationContext, imported: Bool) throws {
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let prefix = ["kotlin", "ranges"].map(interner.intern)
        let range = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("IntRange")]))
        let plain = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Plain")]))
        let mid = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Mid")]))
        #expect(sema.types.isNominalSubtypeSymbol(mid, of: range))
        #expect(mid != range)
        if imported {
            #expect(sema.symbols.symbol(range)?.flags.contains(.importedLibrary) == true)
            #expect(!sema.symbols.isImportedStdlibSymbol(range))
            #expect(!sema.symbols.isSyntheticStubSymbol(range))
            #expect(sema.symbols.symbol(mid)?.flags.contains(.importedLibrary) == true)
            #expect(!sema.symbols.isImportedStdlibSymbol(mid))
            #expect(!sema.symbols.isSyntheticStubSymbol(mid))
        } else {
            let rangeFile = try #require(sema.symbols.sourceFileID(for: range))
            #expect(ctx.sourceManager.origin(of: rangeFile) == .user)
            let midFile = try #require(sema.symbols.sourceFileID(for: mid))
            #expect(ctx.sourceManager.origin(of: midFile) == .user)
        }
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, owner) in [
            ("direct", range), ("safe", range), ("inherited", range), ("inheritedSafe", range),
            ("plain", plain), ("plainSafe", plain),
        ] {
            let ownerInfo = try #require(sema.symbols.symbol(owner))
            let selected = try #require(sema.symbols.lookup(fqName: ownerInfo.fqName + [interner.intern("answer")]))
            let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[selected])
            if imported {
                #expect(sema.symbols.symbol(selected)?.flags.contains(.importedLibrary) == true)
                #expect(!sema.symbols.isImportedStdlibSymbol(selected))
                #expect(!sema.symbols.isSyntheticStubSymbol(selected))
            } else {
                let memberFile = try #require(sema.symbols.sourceFileID(for: selected))
                #expect(ctx.sourceManager.origin(of: memberFile) == .user)
            }
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.enumerated().filter { _, instruction in
                guard case let .virtualCall(symbol, _, _, arguments, _, _, _, dispatch) = instruction else { return false }
                return symbol == selected && arguments.isEmpty && dispatch == .vtable(slot: slot)
            }
            #expect(calls.count == 1, "\(name)")
            #expect(!function.body.contains {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
                return false
            }, "\(name)")
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            if name == "safe" || name.hasSuffix("Safe") {
                let branch = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                if let call = calls.first { #expect(branch < call.offset) }
            }
        }
        let selected = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Child"), interner.intern("answer")]))
        let function = try #require(functions.first { interner.resolve($0.name) == "concrete" })
        #expect(function.body.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
            return false
        })
        #expect(!ctx.diagnostics.hasError)
    }
}
