@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct StdlibProfileArtifactTests {
    private static let minimalArtifact: Result<String, Error> = {
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-stdlib-minimal-test-\(UUID().uuidString)")
            .path
        return Result {
            try StdlibArtifactBuilder.build(
                outputBase: outputBase,
                target: TargetTriple.hostDefault(),
                profile: .minimal
            )
        }
    }()

    private func artifact() throws -> String {
        try Self.minimalArtifact.get()
    }

    private func diagnostics(
        compiling source: String,
        profile: StdlibProfile,
        stdlibLibraryPath: String
    ) throws -> [(code: String, message: String)] {
        try diagnostics(compilingAll: [source], profile: profile, stdlibLibraryPath: stdlibLibraryPath)
    }

    private func diagnostics(
        compilingAll sources: [String],
        profile: StdlibProfile,
        stdlibLibraryPath: String
    ) throws -> [(code: String, message: String)] {
        var result: [(code: String, message: String)] = []
        try withTemporaryFiles(contents: sources) { paths in
            let options = CompilerOptions(
                moduleName: "ProfileDiag",
                inputs: paths,
                outputPath: NSTemporaryDirectory() + "profile-diag-\(UUID().uuidString)",
                emit: .kirDump,
                target: TargetTriple.hostDefault(),
                includeStdlib: false,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false,
                stdlibProfile: profile
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try? runSema(ctx)
            result = ctx.diagnostics.diagnostics.map { ($0.code, $0.message) }
        }
        return result
    }

    @Test
    func compatibilityDirectlyRequiresCurrentVersionAndPreservesRejectionMessages() {
        func evaluate(version: Int?, target: String = "対象😀", profile: String? = nil, requested: String = "full")
            -> LeanStdlibArtifactCompatibility.Outcome {
            LeanStdlibArtifactCompatibility.evaluate(
                formatVersion: version, moduleName: "KSwiftKStdlib", libraryKind: "stdlib",
                kotlinLanguageVersion: "2.4.20", expectedKotlinLanguageVersion: "2.4.20",
                compilerVersion: "compiler", expectedCompilerVersion: "compiler",
                target: target, expectedTarget: "対象😀", profile: profile, requestedProfile: requested,
                stdlibManifestHash: "hash", expectedManifestHash: "hash"
            )
        }

        let outcome = evaluate(version: 2)
        #expect(outcome.formatVersion == 2)
        #expect(outcome.reason == nil)
        for version in [1, Int.max] {
            let invalid = evaluate(version: version, target: "wrong", requested: "minimal")
            #expect(invalid.formatVersion == nil)
            #expect(invalid.reason == "manifest formatVersion must be 2 (obsolete stdlib artifact; rebuild with a compatible compiler)")
        }
        #expect(evaluate(version: 2, target: "wrong").reason == "manifest target does not match 対象😀")
        #expect(evaluate(version: 2, profile: "other", requested: "minimal").reason
            == "manifest stdlibProfile 'full' does not match requested 'minimal'")
        #expect(evaluate(version: 2, profile: "minimal").reason
            == "manifest stdlibProfile 'minimal' does not match requested 'full'")
    }

    @Test
    func minimalArtifactManifestRecordsProfileAndProfileHash() throws {
        let path = try artifact()
        let data = try Data(contentsOf: URL(fileURLWithPath: path).appendingPathComponent("manifest.json"))
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(manifest["stdlibProfile"] as? String == "minimal")
        #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash(profile: .minimal))
        #expect(manifest["stdlibManifestHash"] as? String != BundledStdlib.manifestHash(profile: .full))
    }

    @Test
    func minimalProfileImportDiagnostics() throws {
        let excluded = """
        import java.text.SimpleDateFormat
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.*

        fun usesExcluded() {}
        """
        let kept = """
        import kotlin.math.sqrt
        import kotlin.random.Random
        import kotlinx.io.Buffer

        fun main() {
            println(listOf(3, 1, 2).sorted().map { it * 2 })
            println(sqrt(4.0))
            println(Buffer().size)
        }
        """
        let userPackage = """
        package kotlinx.coroutines.mine

        import kotlinx.coroutines.mine.helper

        fun helper(): Int = 1
        """
        let found = try diagnostics(
            compilingAll: [excluded, kept, userPackage],
            profile: .minimal,
            stdlibLibraryPath: artifact()
        )
        let messages = found.filter { $0.code == "KSWIFTK-LIB-0036" }.map(\.message)
        #expect(messages.count == 3, "\(found)")
        #expect(messages.contains { $0.contains("'java.text.SimpleDateFormat'") })
        #expect(messages.contains { $0.contains("'kotlinx.coroutines.runBlocking'") })
        #expect(messages.contains { $0.contains("'kotlinx.coroutines.flow.*'") })
        #expect(messages.allSatisfy { $0.contains("--profile minimal") })
        #expect(!messages.contains { $0.contains("kotlinx.coroutines.mine") })
        #expect(!found.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" }, "\(found)")
    }

    @Test
    func artifactProfileMustMatchTheRequestedProfile() throws {
        let asFull = try diagnostics(
            compiling: "fun main() { println(1) }",
            profile: .full,
            stdlibLibraryPath: artifact()
        )
        let mismatch = asFull.first { $0.code == "KSWIFTK-LIB-0035" }
        #expect(mismatch != nil, "\(asFull)")
        #expect(mismatch?.message.contains("--profile minimal") == true)
    }

    @Test
    func artifactResolutionStatusWordsPreservePlannerRoutes() {
        #expect([LeanStdlibExplicitArtifactStatus.absent, .pending, .valid, .invalid].map(\.rawValue) == [0, 1, 2, 3])
        #expect([LeanStdlibPackagedArtifactStatus.missing, .invalid, .valid].map(\.rawValue) == [0, 1, 2])
        #expect([LeanStdlibCacheDirectoryStatus.pending, .available, .unavailable].map(\.rawValue) == [0, 1, 2])

        func action(_ explicit: LeanStdlibExplicitArtifactStatus = .absent, _ count: Int? = nil,
                    _ packages: [LeanStdlibPackagedArtifactStatus] = [],
                    _ cache: LeanStdlibCacheDirectoryStatus = .pending) -> LeanStdlibArtifactResolutionAction {
            LeanStdlibArtifactResolutionPlanner.nextAction(
                explicitStatus: explicit, candidateCount: count, packageStatuses: packages, cacheStatus: cache
            )
        }
        #expect(action(.pending) == .inspectExplicit)
        #expect(action(.valid) == .useExplicit)
        #expect(action(.invalid) == .rejectExplicit)
        #expect(action() == .loadPackagedCandidates)
        #expect(action(.absent, 6, [.missing, .invalid]) == .inspectPackaged(2))
        #expect(action(.absent, 6, [.invalid, .valid, .valid]) == .usePackaged(1))
        #expect(action(.absent, 0) == .resolveCacheDirectory)
        #expect(action(.absent, 0, [], .available) == .buildFromCache)
        #expect(action(.absent, 0, [], .unavailable) == .cacheUnavailable)
        #expect(LeanParser.stdlibArtifactResolutionAction(
            explicitStatus: 4, candidateCount: nil, packageStatuses: [], cacheStatus: 0
        ) == nil)
        #expect(LeanParser.stdlibArtifactResolutionAction(
            explicitStatus: 0, candidateCount: 1, packageStatuses: [3], cacheStatus: 0
        ) == nil)
        #expect(LeanParser.stdlibArtifactResolutionAction(
            explicitStatus: 0, candidateCount: 0, packageStatuses: [], cacheStatus: 3
        ) == nil)
    }

    @Test
    func profilesUseSeparateCacheSlots() throws {
        let fm = FileManager.default
        let cacheDirectory = fm.temporaryDirectory
            .appendingPathComponent("kswiftk-profile-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()
        let source = try artifact()
        var minimalBuilds = 0

        let minimalPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory,
            compilerFingerprint: "profile-test",
            profile: .minimal
        ) { base in
            minimalBuilds += 1
            let out = base + ".kklib"
            try fm.copyItem(atPath: source, toPath: out)
            return out
        }
        #expect(URL(fileURLWithPath: minimalPath).lastPathComponent == StdlibProfile.minimal.artifactFileName)
        #expect(minimalBuilds == 1)

        _ = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory,
            compilerFingerprint: "profile-test",
            profile: .minimal
        ) { _ in
            minimalBuilds += 1
            throw StdlibArtifactBuilder.Error.artifactMissing("unexpected rebuild")
        }
        #expect(minimalBuilds == 1)

        var fullBuilderRan = false
        #expect(throws: (any Error).self) {
            _ = try StdlibArtifactCache.resolveOrBuildCached(
                target: target,
                cacheDirectory: cacheDirectory,
                compilerFingerprint: "profile-test",
                profile: .full
            ) { _ in
                fullBuilderRan = true
                throw StdlibArtifactBuilder.Error.artifactMissing("stop")
            }
        }
        #expect(fullBuilderRan)
    }
}
