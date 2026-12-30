#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension LibraryMetadataManifestValidationTests {
    @Test
    func manifestFailuresKeepCanonicalAndRawFallbackPaths() throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let real = parent.appendingPathComponent("real.kklib", isDirectory: true)
        let alias = parent.appendingPathComponent("alias.kklib")
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: parent) }
        try fm.createSymbolicLink(at: alias, withDestinationURL: real)
        let manifest = real.appendingPathComponent("manifest.json")
        let canonicalFallback = alias.resolvingSymlinksInPath().standardizedFileURL
            .appendingPathComponent("metadata.bin").path
        let rawFallback = URL(fileURLWithPath: alias.path).appendingPathComponent("metadata.bin").path
        try #require(canonicalFallback != rawFallback)

        func check(code: String, message: String, path: String, exact: Bool = true) {
            let diagnostics = DiagnosticEngine()
            let info = DataFlowSemaPhase().resolveLibraryManifestInfo(
                libraryDir: alias.path, currentTarget: .hostDefault(), diagnostics: diagnostics
            )
            #expect(!info.isValid)
            #expect(info.metadataPath == path)
            #expect(info.moduleName == nil)
            #expect(info.inlineKIRDir == nil)
            #expect(diagnostics.diagnostics.map(\.code) == [code])
            #expect(diagnostics.diagnostics.first?.severity == .error)
            if exact {
                #expect(diagnostics.diagnostics.first?.message == message)
            } else {
                #expect(diagnostics.diagnostics.first?.message.hasPrefix(message) == true)
            }
        }

        let invalidMessage = "Missing or invalid manifest.json in alias.kklib; library cannot be loaded"
        check(code: "KSWIFTK-LIB-0015", message: invalidMessage, path: canonicalFallback)
        try fm.createDirectory(at: manifest, withIntermediateDirectories: false)
        check(code: "KSWIFTK-LIB-0015", message: invalidMessage, path: canonicalFallback)
        try fm.removeItem(at: manifest)

        let outside = parent.appendingPathComponent("outside.json")
        try "{}".write(to: outside, atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(at: manifest, withDestinationURL: outside)
        check(code: "KSWIFTK-LIB-0018", message: "Manifest path escapes library directory alias.kklib",
              path: canonicalFallback)
        try fm.removeItem(at: manifest)
        try "{ malformed".write(to: manifest, atomically: true, encoding: .utf8)
        check(code: "KSWIFTK-LIB-0015", message: "Invalid JSON in alias.kklib/manifest.json:",
              path: rawFallback, exact: false)
    }

    @Test(arguments: ["absent", "empty", "present"])
    func optionalManifestPathsKeepFallbackAndResolvedPaths(mode: String) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        for name in ["metadata.bin", "other.bin", "member.bin"] {
            try Data().write(to: dir.appendingPathComponent(name))
        }
        try fm.createDirectory(at: dir.appendingPathComponent("inline"), withIntermediateDirectories: false)
        let target = TargetTriple.hostDefault()
        var fields: [String: Any] = [
            "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "Paths",
            "kotlinLanguageVersion": "2.4.20", "compilerVersion": "0.1.0",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
        ]
        if mode == "empty" {
            fields["metadata"] = ""
            fields["inlineKIRDir"] = ""
            fields["bundledMemberIndex"] = ""
        } else if mode == "present" {
            fields["metadata"] = "other.bin"
            fields["inlineKIRDir"] = "inline"
            fields["bundledMemberIndex"] = "member.bin"
        }
        try JSONSerialization.data(withJSONObject: fields).write(to: dir.appendingPathComponent("manifest.json"))
        let diagnostics = DiagnosticEngine()
        let info = DataFlowSemaPhase().resolveLibraryManifestInfo(
            libraryDir: dir.path, currentTarget: target, diagnostics: diagnostics
        )
        let root = dir.resolvingSymlinksInPath().standardizedFileURL
        #expect(info.isValid)
        #expect(info.metadataPath == root.appendingPathComponent(mode == "present" ? "other.bin" : "metadata.bin").path)
        #expect(info.inlineKIRDir == (mode == "present" ? root.appendingPathComponent("inline").path : nil))
        #expect(info.bundledMemberIndexPath == (mode == "present" ? root.appendingPathComponent("member.bin").path : nil))
        #expect(diagnostics.diagnostics.map(\.code) == (mode == "present" ? [] : ["KSWIFTK-LIB-0016"]))
        if mode != "present" {
            #expect(diagnostics.diagnostics.first?.severity == .warning)
        }
    }
}
#endif
