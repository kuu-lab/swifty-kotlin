@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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
