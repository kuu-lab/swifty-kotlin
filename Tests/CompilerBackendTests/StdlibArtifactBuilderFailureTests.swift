@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct StdlibArtifactBuilderFailureTests {
    @Test(arguments: [false, true])
    func invalidStagingArtifactReportsValidationReasonAndCleansBothPaths(corruptManifest: Bool) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var stagingBase: String?
        var stagingArtifact: String?
        var buildCalls = 0
        do {
            _ = try StdlibArtifactCache.resolveOrBuildCached(
                target: TargetTriple.hostDefault(), cacheDirectory: root,
                compilerFingerprint: "invalid-staging-validation-reason"
            ) { outputBase in
                buildCalls += 1
                stagingBase = outputBase
                let artifact = outputBase + ".kklib"
                stagingArtifact = artifact
                // Both staging cleanup paths actually exist before validation.
                try Data([1]).write(to: URL(fileURLWithPath: outputBase))
                try fm.createDirectory(atPath: artifact, withIntermediateDirectories: true)
                if corruptManifest {
                    try Data([0xff]).write(to: URL(fileURLWithPath: artifact + "/manifest.json"))
                }
                return artifact
            }
            Issue.record("Expected invalid staging artifact rejection")
        } catch let StdlibArtifactCache.Error.artifactInvalid(path, reason) {
            #expect(path == stagingArtifact)
            #expect(reason == (corruptManifest
                ? "manifest.json is not valid JSON"
                : "manifest.json is missing, not a regular file, or escapes the artifact"))
        }

        #expect(buildCalls == 1)
        let base = try #require(stagingBase)
        let artifact = try #require(stagingArtifact)
        #expect(!fm.fileExists(atPath: base))
        #expect(!fm.fileExists(atPath: artifact))
        let published = URL(fileURLWithPath: base).deletingLastPathComponent()
            .appendingPathComponent(StdlibProfile.full.artifactFileName)
        #expect(!fm.fileExists(atPath: published.path))
        #expect(fm.fileExists(atPath: published.path + ".lock"))
    }
}
