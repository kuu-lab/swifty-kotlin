@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LibraryManifestSchemaLeanMigrationTests {
    @Test(arguments: [1, 2])
    func oldAndNewLibrariesImport(format: Int) throws {
        let result = try load([
            "formatVersion": format,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": format == 1 ? "2.3.10" : "2.4.20",
            "target": targetSpelling,
            "compilerVersion": "0.1.0",
        ])
        #expect(result.imported)
        #expect(result.diagnostics.isEmpty)
    }

    @Test
    func warningOnlyLegacyLibraryImports() throws {
        let result = try load([
            "formatVersion": 1,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": 24,
            "target": "",
            "libraryKind": "other",
            "stdlibProfile": "custom",
            "stdlibManifestHash": "unused",
            "compilerVersion": "",
        ])
        #expect(result.imported)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LIB-0012", "KSWIFTK-LIB-0013", "KSWIFTK-LIB-0017"])
        #expect(result.diagnostics.map(\.severity) == [.warning, .warning, .warning])
    }

    @Test
    func absentAndWrongTypeFieldsUseMissingFieldDiagnostics() throws {
        let result = try load([
            "formatVersion": "1",
            "compilerVersion": true,
        ])
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == [
            "KSWIFTK-LIB-0010", "KSWIFTK-LIB-0011", "KSWIFTK-LIB-0012", "KSWIFTK-LIB-0013",
        ])
        #expect(result.diagnostics.map(\.severity) == [.error, .error, .warning, .warning])
        #expect(result.diagnostics.first?.message.hasPrefix("Missing or invalid 'formatVersion'") == true)
        #expect(result.diagnostics.dropFirst().first?.message.hasPrefix("Missing 'moduleName'") == true)
    }

    @Test(arguments: StdlibProfile.allCases)
    func matchingStdlibHashUsesDeclaredOrDefaultProfile(profile: StdlibProfile) throws {
        var fields: [String: Any] = [
            "formatVersion": 2,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": "2.4.20",
            "target": targetSpelling,
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(profile: profile),
        ]
        if profile == .minimal {
            fields["stdlibProfile"] = profile.rawValue
        }
        let result = try load(fields, stdlibProfile: profile)
        #expect(result.imported)
        #expect(result.diagnostics.isEmpty)
    }

    @Test
    func missingStdlibTargetAndHashReject() throws {
        let result = try load([
            "formatVersion": 1,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": "2.3.10",
            "target": "",
            "libraryKind": "stdlib",
            "stdlibProfile": "",
            "stdlibManifestHash": "",
        ], stdlibProfile: .full)
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LIB-0013", "KSWIFTK-LIB-0022", "KSWIFTK-LIB-0020"])
        #expect(result.diagnostics.map(\.severity) == [.error, .error, .error])
        #expect(result.diagnostics.first?.message.hasPrefix("Missing 'target' in stdlib artifact") == true)
        #expect(result.diagnostics.dropFirst().first?.message.hasSuffix("is missing 'stdlibManifestHash'") == true)
    }

    @Test
    func stdlibReportsAllSchemaDiagnosticsInOrder() throws {
        let result = try load([
            "formatVersion": -1,
            "moduleName": "",
            "kotlinLanguageVersion": "3.0",
            "target": "other-target",
            "libraryKind": "other",
            "stdlibProfile": "custom",
            "stdlibManifestHash": "other-hash",
            "compilerVersion": "",
        ], stdlibProfile: .full)
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == [
            "KSWIFTK-LIB-0010", "KSWIFTK-LIB-0011", "KSWIFTK-LIB-0012", "KSWIFTK-LIB-0013",
            "KSWIFTK-LIB-0021", "KSWIFTK-LIB-0035", "KSWIFTK-LIB-0022", "KSWIFTK-LIB-0017",
            "KSWIFTK-LIB-0020",
        ])
        #expect(result.diagnostics.map(\.severity) == [
            .error, .error, .error, .error, .error, .error, .error, .warning, .error,
        ])
        #expect(result.diagnostics.first?.message.hasPrefix("Unsupported formatVersion -1") == true)
        #expect(result.diagnostics.first { $0.code == "KSWIFTK-LIB-0022" }?.message.hasSuffix(
            "compiler bundled stdlib hash '\(BundledStdlib.manifestHash())'"
        ) == true)
    }

    @Test
    func hashIsOnlyRequestedForStdlibWithANonemptyHash() throws {
        for isStdlib in [false, true] {
            for hash in [nil, "", "expected"] as [String?] {
                let fields: [String: String] = ["stdlibProfile": "minimal", "stdlibManifestHash": hash]
                    .compactMapValues { $0 }
                let manifest = try JSONDecoder().decode(
                    LibraryManifest.self, from: JSONEncoder().encode(fields)
                )
                var hashRequests: [StdlibProfile] = []
                let plan = try #require(LeanParser.libraryManifestSchema(
                    manifest, currentTarget: targetSpelling, isStdlibArtifact: isStdlib
                ) { profile in
                    hashRequests.append(profile)
                    return "expected"
                })
                #expect(hashRequests == (isStdlib && hash == "expected" ? [.minimal] : []))
                #expect(plan.stdlibProfile == .minimal)
            }
        }
    }

    @Test
    func canonicallyEquivalentTargetsStillMatch() throws {
        let manifest = try JSONDecoder().decode(
            LibraryManifest.self,
            from: Data(#"{"formatVersion":1,"moduleName":"ManifestExample","kotlinLanguageVersion":"2.3.10","target":"cafe\u0301-unknown-os"}"#.utf8)
        )
        let plan = try #require(LeanParser.libraryManifestSchema(
            manifest, currentTarget: "café-unknown-os", isStdlibArtifact: false
        ) { _ in
            Issue.record("A regular library should not request the bundled hash.")
            return ""
        })
        #expect(plan.isValid)
        #expect(plan.issues.isEmpty)
    }

    private var targetSpelling: String {
        let target = TargetTriple.hostDefault()
        return "\(target.arch)-\(target.vendor)-\(target.os)"
    }

    private func load(
        _ schemaFields: [String: Any],
        stdlibProfile: StdlibProfile? = nil
    ) throws -> (imported: Bool, diagnostics: [Diagnostic]) {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appendingPathComponent("manifest-\(UUID()).kklib")
        try fm.createDirectory(at: library.appendingPathComponent("inline-kir"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: library) }

        var fields = schemaFields
        fields["metadata"] = "metadata.bin"
        fields["inlineKIRDir"] = "inline-kir"
        fields["objects"] = ["library.o"]
        try JSONSerialization.data(withJSONObject: fields).write(to: library.appendingPathComponent("manifest.json"))
        try Data().write(to: library.appendingPathComponent("library.o"))

        let records = [
            MetadataRecord(kind: .function, mangledName: "manifest_example", fqName: "manifest.example", typeSignature: "F0<I>"),
        ]
        let encoder = MetadataEncoder()
        let metadata = (fields["formatVersion"] as? Int) == 2
            ? encoder.serializeCompactIndexed(records)
            : Data(encoder.serialize(records).utf8)
        try metadata.write(to: library.appendingPathComponent("metadata.bin"))

        let source = library.appendingPathComponent("consumer.kt")
        try "fun main() {}".write(to: source, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Consumer",
            inputs: [source.path],
            outputPath: library.appendingPathComponent("consumer").path,
            emit: .kirDump,
            searchPaths: [library.path],
            target: .hostDefault(),
            includeStdlib: false,
            stdlibLibraryPath: stdlibProfile.map { _ in library.path },
            allowDefaultStdlibLibrary: false,
            stdlibProfile: stdlibProfile ?? .full
        )
        let diagnostics = DiagnosticEngine()
        let ctx = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: diagnostics,
            interner: StringInterner()
        )
        try runSema(ctx)
        let symbols = try #require(ctx.sema).symbols
        let imported = symbols.lookup(fqName: ["manifest", "example"].map(ctx.interner.intern))
            .flatMap { symbols.symbol($0) }?.flags.contains(.importedLibrary) == true
        return (imported, diagnostics.diagnostics.filter { $0.code.hasPrefix("KSWIFTK-LIB-") })
    }
}
