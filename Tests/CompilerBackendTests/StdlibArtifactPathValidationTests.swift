@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct StdlibArtifactPathValidationTests {
    private struct Role: Sendable {
        let path: String
        let invalid: String
        init(_ path: String, _ reason: String) {
            self.path = path
            invalid = reason
        }
    }

    private static let inlineName = "alpha_inline"
    private static let roles = [
        Role("metadata.bin", "metadata file is missing or escapes the artifact"),
        Role("member.bin", "bundled member index is missing or escapes the artifact"),
        Role("objects/main.o", "an object path is missing or escapes the artifact"),
        Role("prelinked.o", "prelinked runtime object is missing, escapes the artifact, or has an incompatible fingerprint"),
        Role("module.bc", "a bitcode path is missing or escapes the artifact"),
        Role("inline-kir/" + MetadataEncoder.inlineKIRFileName(for: inlineName),
             "inline KIR blob for '\(inlineName)' is missing or is not a regular file"),
    ]

    @Test(arguments: 0..<6)
    func explicitArtifactRegularFileValidationPreservesRoleErrors(_ roleIndex: Int) throws {
        let role = Self.roles[roleIndex]
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let artifact = root.appendingPathComponent("stdlib.kklib", isDirectory: true)
        let target = TargetTriple.hostDefault()
        try fm.createDirectory(at: artifact.appendingPathComponent("objects"), withIntermediateDirectories: true)
        try fm.createDirectory(at: artifact.appendingPathComponent("inline-kir"), withIntermediateDirectories: true)

        let records = [MetadataRecord(kind: .function, mangledName: Self.inlineName, fqName: "test.\(Self.inlineName)", isInline: true)]
        for file in Self.roles {
            let url = artifact.appendingPathComponent(file.path)
            if file.path == "metadata.bin" {
                try MetadataEncoder().serializeCompactIndexed(records).write(to: url)
            } else if file.path == "member.bin" {
                try BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: StringInterner())
                    .write(to: url)
            } else {
                try Data().write(to: url)
            }
        }
        let manifest: [String: Any] = [
            "formatVersion": 2, "sourceVarargStorageABI": "array-v1",
            "moduleName": "KSwiftKStdlib", "libraryKind": "stdlib",
            "kotlinLanguageVersion": "2.4.20", "compilerVersion": CompilerBuildInfo.version,
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "stdlibManifestHash": BundledStdlib.manifestHash(profile: .full),
            "metadata": "metadata.bin", "inlineKIRDir": "inline-kir", "bundledMemberIndex": "member.bin",
            "objects": ["objects/main.o"], "bitcode": ["module.bc"],
            "prelinkedObject": "prelinked.o", "prelinkedObjectIncludesRuntime": true,
            "prelinkedCompilerVersion": CompilerBuildInfo.version, "prelinkedFormatVersion": 1,
            "prelinkedRuntimeFingerprint": "fixture", "prelinkedLinkPlanKey": "fixture",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: artifact.appendingPathComponent("manifest.json"))

        func reason() throws -> String? {
            do {
                let result = try StdlibArtifactCache.resolveOrBuild(
                    target: target, profile: .full, environment: ["KSWIFTK_STDLIB_LIBRARY": artifact.path]
                )
                #expect(result == artifact.standardizedFileURL.path)
                return nil
            } catch let StdlibArtifactCache.Error.explicitArtifactInvalid(_, reason) {
                return reason
            }
        }
        #expect(try reason() == nil)

        let selected = artifact.appendingPathComponent(role.path)
        let internalCopy = artifact.appendingPathComponent("backup.bin")
        let externalCopy = root.appendingPathComponent("outside.bin")
        try fm.moveItem(at: selected, to: internalCopy)
        try fm.copyItem(at: internalCopy, to: externalCopy)
        #expect(try reason() == role.invalid)
        try fm.createDirectory(at: selected, withIntermediateDirectories: false)
        #expect(try reason() == role.invalid)
        try fm.removeItem(at: selected)
        try fm.createSymbolicLink(at: selected, withDestinationURL: externalCopy)
        #expect(try reason() == role.invalid)
        try fm.removeItem(at: selected)
        try fm.createSymbolicLink(at: selected, withDestinationURL: internalCopy)
        #expect(try reason() == nil)
    }
}
