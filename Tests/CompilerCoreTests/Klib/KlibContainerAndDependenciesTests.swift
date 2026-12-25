@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct KlibContainerTests {
    private static var fixturePath: String {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/demo.klib")
            .path
    }

    // MARK: - Packed archive

    @Test
    func readsPackedKlibFixture() throws {
        guard FileManager.default.fileExists(atPath: Self.fixturePath) else {
            return // fixture not present in this checkout
        }
        let container = try KlibContainer(path: Self.fixturePath)
        #expect(container.component == "default")

        let manifest = try container.manifest()
        #expect(manifest.uniqueName == "demo2")
        #expect(manifest.compatibility == .supported)

        let paths = container.entryPaths()
        #expect(paths.contains("ir/irDeclarations.knd"))
        #expect(paths.contains("ir/bodies.knb"))
        #expect(paths.contains("manifest"))
        #expect(container.contains("ir/types.knt"))
        #expect(!container.contains("ir/nonexistent.knt"))
    }

    @Test
    func readRejectsTraversal() throws {
        guard FileManager.default.fileExists(atPath: Self.fixturePath) else { return }
        let container = try KlibContainer(path: Self.fixturePath)
        #expect(throws: KlibFormatError.self) {
            _ = try container.read("../default/manifest")
        }
        #expect(throws: KlibFormatError.self) {
            _ = try container.read("/absolute/path")
        }
        #expect(throws: KlibFormatError.self) {
            _ = try container.read("no/such/entry")
        }
    }

    // MARK: - Unpacked directory

    @Test
    func readsUnpackedKlibDirectory() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let component = root.appendingPathComponent("default")
        try fm.createDirectory(
            at: component.appendingPathComponent("ir"),
            withIntermediateDirectories: true
        )
        defer { try? fm.removeItem(at: root) }

        let manifestText = "unique_name=unpacked\nabi_version=2.3.0\nir_signature_versions=1\n"
        try manifestText.write(
            to: component.appendingPathComponent("manifest"),
            atomically: true, encoding: .utf8
        )
        try "payload".write(
            to: component.appendingPathComponent("ir/files.knf"),
            atomically: true, encoding: .utf8
        )

        // A directory named *.klib is a valid unpacked container.
        let klibDir = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        try fm.createDirectory(at: klibDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: klibDir) }
        try fm.copyItem(at: component, to: klibDir.appendingPathComponent("default"))

        let container = try KlibContainer(path: klibDir.path)
        #expect(container.component == "default")
        let manifest = try container.manifest()
        #expect(manifest.uniqueName == "unpacked")
        #expect(manifest.compatibility == .supported)
        #expect(container.entryPaths().contains("ir/files.knf"))
        #expect(String(decoding: try container.read("ir/files.knf"), as: UTF8.self) == "payload")
        #expect(container.contains("manifest"))
        #expect(throws: KlibFormatError.self) {
            _ = try container.read("../outside")
        }
    }

    @Test
    func rejectsContainerWithoutManifest() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).klib")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try "x".write(to: root.appendingPathComponent("default.txt"), atomically: true, encoding: .utf8)
        #expect(throws: KlibFormatError.self) {
            _ = try KlibContainer(path: root.path)
        }
    }

    // MARK: - Discovery + import pipeline wiring

    @Test
    func discoveryFindsKlibFilesAlongsideKklibDirs() throws {
        guard FileManager.default.fileExists(atPath: Self.fixturePath) else { return }
        let fm = FileManager.default
        let searchDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: searchDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: searchDir) }

        // Packed .klib file inside the search directory.
        try fm.copyItem(
            atPath: Self.fixturePath,
            toPath: searchDir.appendingPathComponent("demo.klib").path
        )
        // Empty .kklib directory bundle.
        try fm.createDirectory(
            at: searchDir.appendingPathComponent("empty.kklib"),
            withIntermediateDirectories: true
        )
        // A non-library entry is ignored.
        try "noise".write(
            to: searchDir.appendingPathComponent("noise.txt"),
            atomically: true, encoding: .utf8
        )

        let found = DataFlowSemaPhase().discoverLibraryDirectories(searchPaths: [searchDir.path])
        #expect(found.contains { $0.hasSuffix("demo.klib") })
        #expect(found.contains { $0.hasSuffix("empty.kklib") })
        #expect(!found.contains { $0.hasSuffix("noise.txt") })

        // A search path may also point directly at the archive file.
        let direct = DataFlowSemaPhase().discoverLibraryDirectories(
            searchPaths: [searchDir.appendingPathComponent("demo.klib").path]
        )
        #expect(direct.count == 1)
        #expect(direct[0].hasSuffix("demo.klib"))
    }

    @Test
    func importLoopLoadsKlibModule() throws {
        guard FileManager.default.fileExists(atPath: Self.fixturePath) else { return }
        let fm = FileManager.default
        let searchDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: searchDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: searchDir) }
        try fm.copyItem(
            atPath: Self.fixturePath,
            toPath: searchDir.appendingPathComponent("demo.klib").path
        )

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "KlibApp",
                emit: .kirDump,
                searchPaths: [searchDir.path],
                includeStdlib: true
            )
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: SymbolTable(),
                types: TypeSystem(),
                diagnostics: diagnostics,
                interner: interner,
                importedInlineFunctions: ImportedInlineFunctionStore()
            )

            #expect(work.klibModules.count == 1)
            #expect(work.klibModules.first?.uniqueName == "demo2")
            #expect(!diagnostics.hasError,
                    "unexpected errors: \(diagnostics.diagnostics.map(\.code))")
            let codes = Set(diagnostics.diagnostics.map(\.code))
            #expect(!codes.contains("KSWIFTK-LIB-0027"))
            // Declaration materialization is implemented; no import warnings.
            #expect(!codes.contains("KSWIFTK-LIB-0028"))
        }
    }

    @Test
    func importLoopRejectsUnrelatedFile() throws {
        let fm = FileManager.default
        let bogus = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        try "definitely not a zip".write(to: bogus, atomically: true, encoding: .utf8)
        defer { try? fm.removeItem(at: bogus) }

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "BogusKlibApp",
                emit: .kirDump,
                searchPaths: [bogus.path],
                includeStdlib: true
            )
            let diagnostics = DiagnosticEngine()
            let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: SymbolTable(),
                types: TypeSystem(),
                diagnostics: diagnostics,
                interner: StringInterner(),
                importedInlineFunctions: ImportedInlineFunctionStore()
            )
            #expect(work.klibModules.isEmpty)
            #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0025" })
        }
    }
}

extension KlibContainerTests {
    @Test(arguments: [true, false])
    func prefersDefaultWithManifest(packed: Bool) throws {
        let entries = (0 ..< 9).map { "candidate\($0)/manifest" } + ["default/manifest"]
        try withSelectionContainer(entries: entries, packed: packed) { path in
            let container = try KlibContainer(path: path)
            #expect(container.component == "default")
        }
    }

    @Test(arguments: [true, false])
    func choosesLeastManifestBearingNameInSwiftStringOrder(packed: Bool) throws {
        let entries = ["e\u{301}/manifest", "z/manifest", "aaa/payload", "default/manifest/"]
        try withSelectionContainer(entries: entries, packed: packed) { path in
            let container = try KlibContainer(path: path)
            #expect(container.component == "z")
        }
    }

    @Test(arguments: [true, false])
    func reportsMissingComponentManifest(packed: Bool) throws {
        try withSelectionContainer(entries: ["manifest", "default/manifest/", "aaa/payload"], packed: packed) { path in
            #expect(throws: KlibFormatError.invalidKlibLayout("no component with a manifest entry")) {
                _ = try KlibContainer(path: path)
            }
        }
    }

    @Test
    func packedCanonicalAliasesKeepTheFirstComponentSpelling() throws {
        let first = "e\u{301}"
        let entries = ["\(first)/payload", "\u{E9}/manifest", "Ω/manifest"]
        try withSelectionContainer(entries: entries, packed: true) { path in
            let container = try KlibContainer(path: path)
            #expect(Array(container.component.utf8) == Array(first.utf8))
            let manifest = try container.manifest()
            #expect(manifest.uniqueName == "selected")
        }
    }

    private func withSelectionContainer(
        entries: [String], packed: Bool, _ body: (String) throws -> Void
    ) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).klib")
        let contents = "unique_name=selected\nabi_version=2.3.0\nir_signature_versions=1\n"
        defer { try? fm.removeItem(at: root) }

        if packed {
            var archive = ZipArchiveTests.ZipBuilder()
            for entry in entries {
                archive.addStored(entry, contents)
            }
            try Data(archive.build()).write(to: root)
        } else {
            for entry in entries {
                let url = root.appendingPathComponent(entry)
                if entry.hasSuffix("/") {
                    try fm.createDirectory(at: url, withIntermediateDirectories: true)
                } else {
                    try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try contents.write(to: url, atomically: true, encoding: .utf8)
                }
            }
        }

        try body(root.path)
    }
}

extension KlibContainerTests {
    @Test(arguments: [true, false])
    func packedComponentPrefersDefaultOrFirstManifest(includeDefault: Bool) throws {
        var builder = ZipArchiveTests.ZipBuilder()
        builder.addStored("zeta/manifest", "zeta")
        builder.addStored("absent/library", "")
        builder.addStored("beta/library", "")
        builder.addStored("beta/manifest", "beta")
        if includeDefault {
            builder.addStored("default/manifest", "default")
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".klib")
        defer { try? FileManager.default.removeItem(at: path) }
        try Data(builder.build()).write(to: path)

        let container = try KlibContainer(path: path.path)
        let expected = includeDefault ? "default" : "beta"
        #expect(container.component == expected)
        #expect(try String(decoding: container.read("manifest"), as: UTF8.self) == expected)
    }
}

@Suite
struct KlibDependencyTests {
    /// Creates an unpacked `.klib` directory containing only a manifest —
    /// enough for `loadKlibModule`/`resolveKlibDependencies`, which do not
    /// touch the IR chunks.
    private static func makeUnpackedKlib(
        in directory: URL,
        name: String,
        depends: [String] = []
    ) throws -> URL {
        let klib = directory.appendingPathComponent("\(name).klib")
            .appendingPathComponent("default")
        try FileManager.default.createDirectory(at: klib, withIntermediateDirectories: true)
        var manifest = """
        unique_name=\(name)
        abi_version=2.3.0
        ir_signature_versions=1

        """
        if !depends.isEmpty {
            manifest += "depends=\(depends.joined(separator: " "))\n"
        }
        try manifest.write(
            to: klib.appendingPathComponent("manifest"),
            atomically: true,
            encoding: .utf8
        )
        return klib.deletingLastPathComponent()
    }

    @Test
    func ordersDependenciesBeforeDependents() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        // Declared in reverse order on purpose — `app` depends on `lib`.
        let app = try Self.makeUnpackedKlib(in: dir, name: "app", depends: ["lib"])
        let lib = try Self.makeUnpackedKlib(in: dir, name: "lib")

        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let appModule = phase.loadKlibModule(path: app.path, diagnostics: diagnostics)
        let libModule = phase.loadKlibModule(path: lib.path, diagnostics: diagnostics)
        let ordered = phase.resolveKlibDependencies(
            [appModule, libModule].compactMap { $0 },
            stdlibPresent: true,
            diagnostics: diagnostics
        )
        #expect(ordered.map(\.uniqueName) == ["lib", "app"])
        #expect(!diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0030" })
    }

    @Test
    func warnsOnMissingDependency() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try Self.makeUnpackedKlib(in: dir, name: "app", depends: ["missinglib"])

        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let appModule = try #require(phase.loadKlibModule(path: app.path, diagnostics: diagnostics))
        let ordered = phase.resolveKlibDependencies(
            [appModule],
            stdlibPresent: true,
            diagnostics: diagnostics
        )
        #expect(ordered.map(\.uniqueName) == ["app"])
        let missing = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0030" }
        #expect(missing.count == 1)
        #expect(missing.first?.message.contains("missinglib") == true)
    }

    @Test
    func stdlibDependencyResolvesToBundledStdlib() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = try Self.makeUnpackedKlib(in: dir, name: "app", depends: ["stdlib"])

        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let appModule = try #require(phase.loadKlibModule(path: app.path, diagnostics: diagnostics))
        _ = phase.resolveKlibDependencies(
            [appModule], stdlibPresent: true, diagnostics: diagnostics
        )
        #expect(!diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0030" })

        let withoutStdlib = DiagnosticEngine()
        _ = phase.resolveKlibDependencies(
            [appModule], stdlibPresent: false, diagnostics: withoutStdlib
        )
        #expect(withoutStdlib.diagnostics.contains { $0.code == "KSWIFTK-LIB-0030" })
    }

    @Test
    func preservesFirstModulePostorderAndMissingWarningOrder() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }

        let app = try Self.makeUnpackedKlib(in: dir, name: "app", depends: [
            "before", "middle", "between", "shared", "last", "middle", "stdlib", "after",
        ])
        let shadow = try Self.makeUnpackedKlib(
            in: dir.appendingPathComponent("shadow"), name: "middle", depends: ["shadowOnly"]
        )
        let middle = try Self.makeUnpackedKlib(in: dir, name: "middle", depends: [
            "app", "nested", "café", "nested", "middleEnd",
        ])
        let shared = try Self.makeUnpackedKlib(
            in: dir, name: "cafe\u{301}", depends: ["shared", "leaf"]
        )
        let last = try Self.makeUnpackedKlib(in: dir, name: "last", depends: ["lastMissing"])
        let stdlib = try Self.makeUnpackedKlib(in: dir, name: "stdlib", depends: ["stdlibMissing"])
        let independent = try Self.makeUnpackedKlib(in: dir, name: "independent", depends: ["tail"])

        let phase = DataFlowSemaPhase()
        let diagnostics = DiagnosticEngine()
        let paths = [app, middle, last, shadow, shared, independent, stdlib]
        let modules = try paths.map { path in
            try #require(phase.loadKlibModule(path: path.path, diagnostics: diagnostics))
        }
        let ordered = phase.resolveKlibDependencies(modules, stdlibPresent: true, diagnostics: diagnostics)
        #expect(ordered.map(\.path) == [shared, middle, last, stdlib, app, independent].map(\.path))

        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0030" }.map(\.message)
        let expected = [
            ("app", "before"), ("middle", "nested"), ("cafe\u{301}", "shared"), ("cafe\u{301}", "leaf"),
            ("middle", "middleEnd"), ("app", "between"), ("app", "shared"), ("last", "lastMissing"),
            ("stdlib", "stdlibMissing"), ("app", "after"), ("independent", "tail"),
        ]
        #expect(warnings == expected.map { name, dependency in
            "klib '\(name)' depends on '\(dependency)' which was not found on the library search path"
        })
    }

    @Test
    func importLoopWarnsOnMissingKlibDependency() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        _ = try Self.makeUnpackedKlib(in: dir, name: "app", depends: ["missinglib"])

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "KlibDepApp",
                emit: .kirDump,
                searchPaths: [dir.path],
                includeStdlib: true
            )
            let diagnostics = DiagnosticEngine()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: SymbolTable(),
                types: TypeSystem(),
                diagnostics: diagnostics,
                interner: StringInterner(),
                importedInlineFunctions: ImportedInlineFunctionStore()
            )
            // The manifest-only klib fails IR decode (LIB-0028) but the
            // dependency check still runs and reports the missing module.
            #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0030" })
        }
    }
}
