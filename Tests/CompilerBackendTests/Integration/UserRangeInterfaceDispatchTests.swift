@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite
struct UserRangeInterfaceDispatchTests {
    private static let declarations = """
        package kotlin.ranges
        interface OpenEndRange<T> {
            fun isEmpty(): Boolean
            operator fun contains(value: T): Boolean
        }
        class Own : OpenEndRange<Int> {
            override fun isEmpty(): Boolean = true
            override fun contains(value: Int): Boolean = value == 7
        }
        interface Box<T> { operator fun contains(value: T): Boolean }
        """

    private static let calls = """
        fun direct(r: OpenEndRange<Int>): Boolean = r.isEmpty()
        fun directContains(r: OpenEndRange<Int>): Boolean = r.contains(7)
        fun safe(r: OpenEndRange<Int>?): Boolean? = r?.isEmpty()
        fun safeContains(r: OpenEndRange<Int>?): Boolean? = r?.contains(7)
        fun directConcrete(r: Own): Boolean = r.isEmpty()
        fun containsConcrete(r: Own): Boolean = r.contains(7)
        fun boxControl(r: Box<Int>): Boolean = r.contains(7)
        """

    @Test
    func actualUserRangeInterfaceMembersKeepOrdinaryItableDispatch() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + Self.calls,
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        try checkDispatch(ctx, imported: false)
    }

    @Test
    func projectArtifactImportsKeepActualUserRangeInterfaceDispatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("RangeInterfaceProject.kklib")
        try withTemporaryFile(contents: Self.declarations) { input in
            let options = CompilerOptions(
                moduleName: "RangeInterfaceProject", inputs: [input],
                outputPath: library.path, emit: .library, target: defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.ranges.OpenEndRange
            import kotlin.ranges.Own
            import kotlin.ranges.Box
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
        let range = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("OpenEndRange")]))
        if imported {
            #expect(sema.symbols.symbol(range)?.flags.contains(.importedLibrary) == true)
            #expect(!sema.symbols.isImportedStdlibSymbol(range))
            #expect(!sema.symbols.isSyntheticStubSymbol(range))
        } else {
            let file = try #require(sema.symbols.sourceFileID(for: range))
            #expect(ctx.sourceManager.origin(of: file) == .user)
        }
        let box = try #require(sema.symbols.lookup(fqName: prefix + [interner.intern("Box")]))
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: kir)
        for (name, owner, member, arity) in [
            ("direct", range, "isEmpty", 0), ("safe", range, "isEmpty", 0),
            ("directContains", range, "contains", 1), ("safeContains", range, "contains", 1),
            ("boxControl", box, "contains", 1),
        ] {
            let ownerInfo = try #require(sema.symbols.symbol(owner))
            let selected = try #require(sema.symbols.lookup(fqName: ownerInfo.fqName + [interner.intern(member)]))
            if imported {
                #expect(sema.symbols.symbol(selected)?.flags.contains(.importedLibrary) == true)
                #expect(!sema.symbols.isImportedStdlibSymbol(selected))
                #expect(!sema.symbols.isSyntheticStubSymbol(selected))
            }
            let slot = try #require(sema.symbols.nominalLayout(for: owner)?.vtableSlots[selected])
            let expectedDispatch = KIRDispatchKind.itableDynamic(
                interfaceTypeID: RuntimeTypeCheckToken.stableNominalTypeID(symbol: owner, sema: sema, interner: interner),
                methodSlot: slot
            )
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            let calls = function.body.enumerated().filter { _, instruction in
                guard case let .virtualCall(symbol, _, _, arguments, _, _, _, dispatch) = instruction
                else { return false }
                return symbol == selected && arguments.count == arity && dispatch == expectedDispatch
            }
            #expect(calls.count == 1, "\(name)")
            #expect(!function.body.contains {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
                return false
            }, "\(name)")
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == selected })
            if name.hasPrefix("safe") {
                let branch = try #require(function.body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                if let call = calls.first { #expect(branch < call.offset) }
            }
        }
        for (name, member) in [("directConcrete", "isEmpty"), ("containsConcrete", "contains")] {
            let selected = try #require(sema.symbols.lookup(
                fqName: prefix + [interner.intern("Own"), interner.intern(member)]
            ))
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            #expect(function.body.contains {
                if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == selected }
                return false
            }, "\(name)")
        }
        #expect(!ctx.diagnostics.hasError)
    }
}
