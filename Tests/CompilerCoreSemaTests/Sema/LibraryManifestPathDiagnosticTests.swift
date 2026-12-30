#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LibraryMetadataManifestValidationTests {
    @Test(arguments: [false, true], [false, true])
    func pathFailuresPreserveOrderAndOrdinaryWarnings(stdlib: Bool, escapes: Bool) throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = parent.appendingPathComponent("probe.kklib", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }
        try Data().write(to: dir.appendingPathComponent("metadata.bin"))
        try Data().write(to: dir.appendingPathComponent("inline-file"))
        let target = TargetTriple.hostDefault()

        var objects = ["missing.o"]
        if escapes { objects.append("../outside.o") }
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "Probe",
            "libraryKind": stdlib ? "stdlib" : "library",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
            "kotlinLanguageVersion": "2.4.20",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "compilerVersion": "0.1.0",
            "metadata": "metadata.bin",
            "objects": objects,
            "inlineKIRDir": "inline-file",
            "bundledMemberIndex": "missing-index.bin",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: dir.appendingPathComponent("manifest.json"))

        let diagnostics = DiagnosticEngine()
        let info = DataFlowSemaPhase().resolveLibraryManifestInfo(
            libraryDir: dir.path, currentTarget: target,
            diagnostics: diagnostics, isStdlibArtifact: stdlib
        )
        let pathDiagnostics = diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-LIB-0014" || $0.code == "KSWIFTK-LIB-0018"
        }
        let expectedCodes = ["KSWIFTK-LIB-0014"]
            + (escapes ? ["KSWIFTK-LIB-0018"] : [])
            + ["KSWIFTK-LIB-0014", "KSWIFTK-LIB-0014"]
        #expect(pathDiagnostics.map(\.code) == expectedCodes)
        #expect(pathDiagnostics.map { $0.severity == .error }
            == [stdlib] + (escapes ? [true] : []) + [stdlib, stdlib])
        let canonical = dir.resolvingSymlinksInPath().standardizedFileURL
        let expectedMessages = ["Object file is missing or is not a regular file at 'missing.o' referenced by probe.kklib/manifest.json"]
            + (escapes ? ["Object path '../outside.o' escapes library directory probe.kklib"] : [])
            + [
                "Inline KIR path '\(canonical.appendingPathComponent("inline-file").path)' is not a directory in probe.kklib/manifest.json",
                "Bundled member index is missing or is not a regular file at '\(canonical.appendingPathComponent("missing-index.bin").path)' referenced by probe.kklib/manifest.json",
            ]
        #expect(pathDiagnostics.map(\.message) == expectedMessages)
        #expect(info.isValid == (!stdlib && !escapes))
    }
}
#endif
