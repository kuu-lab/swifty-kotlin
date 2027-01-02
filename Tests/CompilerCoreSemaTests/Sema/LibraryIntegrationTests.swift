#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension LibMetadataImportIntegrationTests {
    @Test func testWildcardImportResolvesKklibSymbolInScope() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ScopeLib",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=3
        package _ fq=sc.util schema=v1
        function _ fq=sc.util.compute schema=v1 arity=1 sig=F1<I,I>
        class _ fq=sc.util.Engine schema=v1
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "sc.util"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "sc.util.compute", arity: 1, typeSignature: "F1<I,I>"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "sc.util.Engine"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let source = """
        import sc.util.*
        fun main(): Int = compute(42)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "ScopeApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)

            // Verify the symbol is present
            let computeSymbol = sema.symbols.lookupAll(fqName: ["sc", "util", "compute"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in
                    symbol.kind == .function && symbol.flags.contains(.synthetic)
                }
            #expect(computeSymbol != nil, "Wildcard import should make library function 'compute' available")

            // Verify no SEMA/TYPE diagnostics (proves the symbol resolved in scope)
            let semaErrors = ctx.diagnostics.diagnostics.filter {
                $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE"))
            }
            let semaErrorsEmpty = semaErrors.isEmpty
            #expect(semaErrorsEmpty, "Wildcard import should resolve library function without errors: \(semaErrors.map(\.code))")
        }
    }

    @Test func testDefaultImportResolvesKklibSymbolInScope() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "StdlibDefault",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=3
        package _ fq=kotlin schema=v1
        package _ fq=kotlin.text schema=v1
        function _ fq=kotlin.text.isBlank schema=v1 arity=1 sig=F1<Lkotlin_String;,Z>
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "kotlin"),
            MetadataRecord(kind: .package, mangledName: "_", fqName: "kotlin.text"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "kotlin.text.isBlank", arity: 1, typeSignature: "F1<Lkotlin_String;,Z>"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let source = """
        fun main(): Boolean = isBlank("")
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "DefaultScopeApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let isBlankSymbol = sema.symbols.lookupAll(fqName: ["kotlin", "text", "isBlank"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in
                    symbol.kind == .function && symbol.flags.contains(.synthetic)
                }
            #expect(isBlankSymbol != nil, "Default import should make library function 'isBlank' from kotlin.text available")

            let semaErrors = ctx.diagnostics.diagnostics.filter {
                $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE"))
            }
            let semaErrorsEmpty = semaErrors.isEmpty
            #expect(semaErrorsEmpty, "Default import should resolve library function without errors: \(semaErrors.map(\.code))")
        }
    }

    @Test func testWildcardImportWithoutExplicitPackageRecordInMetadata() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "NoPackageRecord",
          "metadata": "metadata.bin"
        }
        """
        // Metadata has no explicit package records; packages should be synthesized
        let metadata = """
        symbols=2
        function _ fq=np.api.doWork schema=v1 arity=0
        class _ fq=np.api.Worker schema=v1
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .function, mangledName: "_", fqName: "np.api.doWork", arity: 0),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "np.api.Worker"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let source = """
        import np.api.*
        fun main() = doWork()
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "NoPackageApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)

            // Verify synthetic package was created
            let packageSymbol = sema.symbols.lookupAll(fqName: ["np", "api"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.kind == .package }
            #expect(packageSymbol != nil, "Synthetic package 'np.api' should be created even without explicit package record")

            let doWorkSymbol = sema.symbols.lookupAll(fqName: ["np", "api", "doWork"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in
                    symbol.kind == .function && symbol.flags.contains(.synthetic)
                }
            #expect(doWorkSymbol != nil, "Wildcard import should resolve function from synthesized package")

            let semaErrors = ctx.diagnostics.diagnostics.filter {
                $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE"))
            }
            let semaErrorsEmpty = semaErrors.isEmpty
            #expect(semaErrorsEmpty, "No SEMA errors expected: \(semaErrors.map(\.code))")
        }
    }

    @Test func testMultipleKklibWildcardImportsCoexist() throws {
        let fm = FileManager.default

        // Create first library
        let baseDir1 = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir1 = baseDir1.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir1, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir1) }

        let manifest1 = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "LibA",
          "metadata": "metadata.bin"
        }
        """
        let metadata1 = """
        symbols=2
        package _ fq=lib.a schema=v1
        function _ fq=lib.a.funcA schema=v1 arity=0
        """
        try manifest1.write(to: libDir1.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records1 = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "lib.a"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "lib.a.funcA", arity: 0),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records1, recordBodies: metadata1.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir1.appendingPathComponent("metadata.bin"), options: .atomic)

        // Create second library
        let baseDir2 = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir2 = baseDir2.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir2, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir2) }

        let manifest2 = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "LibB",
          "metadata": "metadata.bin"
        }
        """
        let metadata2 = """
        symbols=2
        package _ fq=lib.b schema=v1
        function _ fq=lib.b.funcB schema=v1 arity=0
        """
        try manifest2.write(to: libDir2.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records2 = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "lib.b"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "lib.b.funcB", arity: 0),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records2, recordBodies: metadata2.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir2.appendingPathComponent("metadata.bin"), options: .atomic)

        let source = """
        import lib.a.*
        import lib.b.*
        fun main() {
            funcA()
            funcB()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "MultiLibApp",
                emit: .kirDump,
                searchPaths: [libDir1.path, libDir2.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)

            let funcA = sema.symbols.lookupAll(fqName: ["lib", "a", "funcA"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.flags.contains(.synthetic) }
            let funcB = sema.symbols.lookupAll(fqName: ["lib", "b", "funcB"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.flags.contains(.synthetic) }
            #expect(funcA != nil, "funcA from lib.a should be resolved via wildcard import")
            #expect(funcB != nil, "funcB from lib.b should be resolved via wildcard import")

            let semaErrors = ctx.diagnostics.diagnostics.filter {
                $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE"))
            }
            let semaErrorsEmpty = semaErrors.isEmpty
            #expect(semaErrorsEmpty, "No SEMA errors expected with multiple library wildcard imports: \(semaErrors.map(\.code))")
        }
    }

    @Test func testPackageSymbolCreatedEvenWhenNonPackageSymbolExistsAtSamePath() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "CoexistLib",
          "metadata": "metadata.bin"
        }
        """
        // Library has both a class 'cx.util' and functions under package 'cx.util'
        let metadata = """
        symbols=3
        class _ fq=cx.util schema=v1
        function _ fq=cx.util.process schema=v1 arity=0
        function _ fq=cx.util.transform schema=v1 arity=1 sig=F1<I,I>
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "cx.util"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "cx.util.process", arity: 0),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "cx.util.transform", arity: 1, typeSignature: "F1<I,I>"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let source = """
        import cx.util.*
        fun main() = process()
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "CoexistApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)

            // Verify the package symbol was created despite the class 'cx.util' existing
            let packageSymbol = sema.symbols.lookupAll(fqName: ["cx", "util"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.kind == .package }
            #expect(packageSymbol != nil, "Package 'cx.util' should be created even when class 'cx.util' exists")

            let processSymbol = sema.symbols.lookupAll(fqName: ["cx", "util", "process"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in
                    symbol.kind == .function && symbol.flags.contains(.synthetic)
                }
            #expect(processSymbol != nil, "Wildcard import should resolve 'process' even when non-package symbol coexists at package path")

            let semaErrors = ctx.diagnostics.diagnostics.filter {
                $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE"))
            }
            let semaErrorsEmpty = semaErrors.isEmpty
            #expect(semaErrorsEmpty, "No SEMA errors expected: \(semaErrors.map(\.code))")
        }
    }

    @Test func testDefaultImportFromMultipleStdlibPackagesInKklib() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "StdlibMulti",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=5
        package _ fq=kotlin schema=v1
        package _ fq=kotlin.collections schema=v1
        package _ fq=kotlin.text schema=v1
        function _ fq=kotlin.collections.listOf schema=v1 arity=0 sig=F0<A>
        function _ fq=kotlin.text.trim schema=v1 arity=1 sig=F1<Lkotlin_String;,Lkotlin_String;>
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "kotlin"),
            MetadataRecord(kind: .package, mangledName: "_", fqName: "kotlin.collections"),
            MetadataRecord(kind: .package, mangledName: "_", fqName: "kotlin.text"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "kotlin.collections.listOf", arity: 0, typeSignature: "F0<A>"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "kotlin.text.trim", arity: 1, typeSignature: "F1<Lkotlin_String;,Lkotlin_String;>"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let source = """
        fun main() {
            listOf()
            trim("")
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "MultiStdlibApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: false
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)

            let listOfSymbol = sema.symbols.lookupAll(fqName: ["kotlin", "collections", "listOf"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.flags.contains(.synthetic) }
            let trimSymbol = sema.symbols.lookupAll(fqName: ["kotlin", "text", "trim"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.flags.contains(.synthetic) }
            #expect(listOfSymbol != nil, "Default import should resolve 'listOf' from kotlin.collections")
            #expect(trimSymbol != nil, "Default import should resolve 'trim' from kotlin.text")

            let semaErrors = ctx.diagnostics.diagnostics.filter {
                $0.severity == .error && ($0.code.hasPrefix("KSWIFTK-SEMA") || $0.code.hasPrefix("KSWIFTK-TYPE"))
            }
            let semaErrorsEmpty = semaErrors.isEmpty
            #expect(semaErrorsEmpty, "No SEMA errors expected: \(semaErrors.map(\.code))")
        }
    }
}

/// A single source file with unresolved kmath dependencies must report Sema
/// diagnostics instead of trapping while compiling a library.
@Suite
struct UnresolvedDependencyLibraryEmissionTests {
    @Test
    func reportsUnresolvedDependenciesWithoutTrappingDuringLibraryEmit() throws {
        TestStdlibCache.shared.prepare()
        let stdlibPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/KUU-4421/XYColumnarData.kt")
        let source = try String(contentsOf: fixture, encoding: .utf8)

        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let options = CompilerOptions(
                moduleName: "XYColumnarData",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .library,
                target: defaultTargetTriple(),
                includeStdlib: false,
                stdlibLibraryPath: stdlibPath,
                allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver().runForTesting(options: options)

            #expect(result.exitCode == 1)
            #expect(result.diagnostics.contains { $0.severity == .error })
            #expect(result.diagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
        }
    }
}
#endif
