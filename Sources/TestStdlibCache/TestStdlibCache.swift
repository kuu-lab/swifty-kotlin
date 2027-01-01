import CompilerBackend
import CompilerCore
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

private enum TestStdlibCacheError: Error, CustomStringConvertible {
    case compilerFingerprintUnavailable(String?)
    case artifactMissing(String)
    case forbiddenFixturePreparation
    case ordinaryFixtureReuseNotConfigured
    case lockFileCreateFailed(String, Int32)
    case lockFailed(String, Int32)

    var description: String {
        switch self {
        case .compilerFingerprintUnavailable(let detail):
            if let detail {
                return "Could not identify the loaded compiler binary (\(detail)); refusing to reuse a shared stdlib artifact"
            }
            return "Could not identify the loaded compiler binary; refusing to reuse a shared stdlib artifact"
        case .forbiddenFixturePreparation:
            return "KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1 forbids ordinary fixture stdlib preparation"
        case .ordinaryFixtureReuseNotConfigured:
            return "Ordinary fixture stdlib reuse requires an explicit KSWIFTK_STDLIB_CACHE_DIR and no fixture root override"
        case .artifactMissing(let path):
            return "Shared stdlib artifact was not produced at \(path)"
        case .lockFileCreateFailed(let path, let errnoCode):
            return "Could not create lock file '\(path)': errno \(errnoCode)"
        case .lockFailed(let path, let errnoCode):
            return "Could not acquire lock file '\(path)': errno \(errnoCode)"
        }
    }
}

/// Builds a single shared bundled-stdlib `.kklib` and publishes it through
/// ``CompilerOptions/defaultStdlibLibraryPath`` so that every test that asks for
/// bundled stdlib can reuse the precompiled artifact instead of recompiling the
/// frontend-to-KIR pipeline.
///
/// The artifact path is content-addressed by what it's built from — see
/// `contentKey()` — rather than fixed. An artifact at a given content key's
/// path is only ever written by the atomic rename at the end of
/// `resolveOrBuildArtifact`, so if it exists it is always a complete, correct
/// build for that key; nothing in this type ever deletes an existing
/// artifact. A different key (different stdlib source or compiler binary)
/// simply resolves to a different path alongside it.
///
/// This matters because readers of the published path — such as another
/// `swift test` process launch sharing the same `.build` directory — never
/// hold this class's lock while they read; they
/// were simply handed a path by an earlier, already-returned `prepare()`
/// call. An earlier version of this cache used one fixed path plus an
/// mtime/size "staleness" check, and deleted-then-rebuilt in place when that
/// check said stale. Because the check treats an unresolvable fingerprint as
/// "stale", and that fingerprint search
/// could fail to locate the test binary under some build layouts, a fresh
/// process could decide a perfectly valid, in-use artifact was stale and
/// delete it out from under a worker that was still reading it. Content
/// addressing removes the delete entirely: "stale" is just "no artifact
/// exists yet at this key's path," which never requires touching another
/// key's path.
public final class TestStdlibCache: @unchecked Sendable {
    enum ProducerRecipe: Equatable {
        case sharedDefault
        case ordinaryFixture
    }

    public static let shared = TestStdlibCache()

    private let lock = NSRecursiveLock()
    private var didPrepare = false

    public func prepare() {
        // CI's Lean FFI lane must never enter shared stdlib preparation, even
        // when this process has already prepared or could reuse an artifact.
        guard ProcessInfo.processInfo.environment["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] != "1" else {
            fatalError("[TestStdlibCache] KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1 forbids TestStdlibCache.prepare(); select an FFI-only test that does not prepare bundled stdlib.")
        }
        lock.lock()
        defer { lock.unlock() }

        guard !didPrepare else { return }
        didPrepare = true

        do {
            let path = try build()
            CompilerOptions.defaultStdlibLibraryPath = path
        } catch {
            let message = "[TestStdlibCache] Failed to build shared stdlib artifact: \(error)\n"
            FileHandle.standardError.write(Data(message.utf8))
        }
    }

    public static func shouldReuseOrdinaryFixture(environment: [String: String]) -> Bool {
        // The existing explicit shared cache is an opt-in for independent
        // focused invocations; broad/nightly fresh suites retain their existing
        // one-producer-per-process and fixture-root lifetime.
        environment["KSWIFTK_TEST_ARTIFACT_TMPDIR"] == nil
            && environment["KSWIFTK_STDLIB_CACHE_DIR"]?.isEmpty == false
    }

    /// An ordinary output-only consumer may reuse the exact regression-fixture
    /// producer across test processes. Never publish it as the default library:
    /// that producer has different reflection and parallel-build options.
    public func ordinaryFixtureArtifact() throws -> String {
        guard ProcessInfo.processInfo.environment["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] != "1" else {
            throw TestStdlibCacheError.forbiddenFixturePreparation
        }
        guard Self.shouldReuseOrdinaryFixture(environment: ProcessInfo.processInfo.environment) else {
            throw TestStdlibCacheError.ordinaryFixtureReuseNotConfigured
        }
        let path = try build(recipe: .ordinaryFixture)
        try Self.requireFixtureArtifactShape(path)
        return path
    }

    private func build(recipe: ProducerRecipe = .sharedDefault) throws -> String {
        let fm = FileManager.default
        let buildURL = Self.cacheDirectory(
            currentDirectoryPath: fm.currentDirectoryPath,
            environment: ProcessInfo.processInfo.environment
        )
        var compilerFingerprint: String?
        var identityFailure: String?
        var keyedOn = ""
        switch TestStdlibCompilerIdentity.currentWithDiagnostics() {
        case .success(let identity):
            if let leanParser = Self.leanParserFingerprint(resourceDirectories: Self.leanParserResourceDirectories()) {
                (compilerFingerprint, keyedOn) = Self.compilerFingerprint(
                    imageURL: Self.currentCompilerImageURL(),
                    loadedUUID: Self.loadedImageUUID(),
                    context: "\(identity)|\(leanParser)"
                )
                if compilerFingerprint == nil {
                    identityFailure = "could not hash the loaded compiler image (missing or changed while reading)"
                }
            } else {
                identityFailure = "could not hash the Lean parser library"
            }
        case .failure(let reason):
            identityFailure = reason.description
        }
        let manifestHash = BundledStdlib.manifestHash()
        let key = try Self.contentKey(
            manifestHash: manifestHash,
            compilerFingerprint: compilerFingerprint,
            failureDetail: identityFailure,
            recipe: recipe
        )
        let logKey = recipe == .ordinaryFixture ? key : String(key.prefix(12))
        var built = false
        let path = try Self.resolveOrBuildArtifact(
            buildDirectory: buildURL,
            contentKey: key,
            fileManager: fm
        ) { outputBase in
            built = true
            Self.log("building the stdlib artifact for key \(logKey): no artifact yet; keyed on \(keyedOn)")
            if recipe == .ordinaryFixture {
                return try Self.buildFreshFixtureArtifact(outputBase: outputBase)
            }
            return try StdlibArtifactBuilder.build(outputBase: outputBase, target: TargetTriple.hostDefault())
        }
        Self.log("\(built ? "built" : "reusing") key \(logKey) at \(path); keyed on \(keyedOn)")
        return path
    }

    /// The previous StdlibArtifactRegressionTests producer, shared with the
    /// ordinary fixture cache so its linked module is part of the content key.
    /// Explicit freshness tests still call this directly in their own root.
    static func fixtureOptions(outputBase: String) -> CompilerOptions {
        CompilerOptions(
            moduleName: "KSwiftKStdlib", inputs: [], outputPath: outputBase,
            emit: .library, target: TargetTriple.hostDefault(),
            frontendFlags: [], runtimeFlags: [],
            includeStdlib: true, stdlibOnly: true,
            allowDefaultStdlibLibrary: false, stdlibProfile: .full
        )
    }

    public static func buildFreshFixtureArtifact(outputBase: String) throws -> String {
        guard ProcessInfo.processInfo.environment["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] != "1" else {
            throw TestStdlibCacheError.forbiddenFixturePreparation
        }
        let context = CompilationContext(
            options: fixtureOptions(outputBase: outputBase),
            sourceManager: SourceManager(), diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        do {
            try LoadSourcesPhase().run(context)
            try LexPhase().run(context)
            try ParsePhase().run(context)
            try BuildASTPhase().run(context)
            try SemaPhase().run(context)
            try BuildKIRPhase().run(context)
            try requireNoFixtureDiagnostics(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
            try requireNoFixtureDiagnostics(context)
        } catch {
            throw CompilerPipelineError.invalidInput(
                "Fresh stdlib artifact build failed: \(error); diagnostics: \(context.diagnostics.diagnostics)"
            )
        }
        let path = outputBase + ".kklib"
        try requireFixtureArtifactShape(path)
        return path
    }

    private static func requireNoFixtureDiagnostics(_ context: CompilationContext) throws {
        guard context.diagnostics.hasError else { return }
        throw CompilerPipelineError.invalidInput(
            "Unexpected diagnostics: " + context.diagnostics.diagnostics
                .map { $0.code + ": " + $0.message }.joined(separator: ", ")
        )
    }

    static func requireFixtureArtifactShape(_ path: String) throws {
        for (component, directory) in [
            ("", true), ("/manifest.json", false), ("/metadata.bin", false),
            ("/objects", true), ("/inline-kir", true),
        ] {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path + component, isDirectory: &isDirectory),
                  isDirectory.boolValue == directory else {
                throw TestStdlibCacheError.artifactMissing(path + component)
            }
        }
    }

    static func compilerFingerprint(
        imageURL: URL?,
        loadedUUID: Data?,
        context: String
    ) -> (fingerprint: String?, keyedOn: String) {
        do {
            let objects = try LinkedObjectFingerprint.fingerprint(imageURL: imageURL, loadedUUID: loadedUUID)
            return ("\(objects)|\(context)", "compiler objects")
        } catch {
            return (
                fullImageFingerprint(imageURL: imageURL, context: context),
                "the whole test binary, because \(error)"
            )
        }
    }

    private static func log(_ message: String) {
        FileHandle.standardError.write(Data("[TestStdlibCache] \(message)\n".utf8))
    }

    static func leanParserResourceDirectories(mainBundleURL: URL = Bundle.main.bundleURL) -> [URL] {
        guard var bundleURL = try? BundledStdlib.stdlibResourceRoot().deletingLastPathComponent() else { return [] }
        let embedded = bundleURL.appendingPathComponent("LeanParserResources", isDirectory: true)
        while bundleURL.pathExtension != "bundle", bundleURL.pathComponents.count > 1 {
            bundleURL.deleteLastPathComponent()
        }
        let sibling = Bundle(url: mainBundleURL.deletingLastPathComponent()
            .appendingPathComponent(bundleURL.lastPathComponent))?
            .resourceURL?.appendingPathComponent("LeanParserResources", isDirectory: true)
        guard let sibling, sibling.standardizedFileURL != embedded.standardizedFileURL,
              FileManager.default.fileExists(atPath: sibling.path)
        else { return [embedded] }
        return [sibling, embedded]
    }

    static func leanParserFingerprint(resourceDirectories: [URL]) -> String? {
        #if os(Linux)
        let libraries = ["liblean_parser.so", "libleanshared.so"]
        #else
        let libraries = ["liblean_parser.dylib"]
        #endif
        let paths = resourceDirectories.flatMap { directory in
            libraries.map { directory.appendingPathComponent($0).path }
        }
        let digests = paths.compactMap { CompilerImageIdentity.stableFileHash($0) }
        return !paths.isEmpty && digests.count == paths.count ? digests.joined(separator: "|") : nil
    }

    static func loadedImageUUID() -> Data? {
        #if canImport(Darwin)
        let anchor: @convention(c) () -> Void = testStdlibCacheImageAnchor
        var info = Dl_info()
        guard dladdr(unsafeBitCast(anchor, to: UnsafeRawPointer.self), &info) != 0,
              let base = info.dli_fbase
        else { return nil }
        let commandBytes = Int(base.load(fromByteOffset: 20, as: UInt32.self))
        let header = UnsafeRawBufferPointer(start: base, count: 32 + commandBytes)
        return LinkedObjectFingerprint.parse(header, readsDebugMap: false)?.uuid
        #else
        return nil
        #endif
    }

    /// Opt in to a directory shared by test processes with the same exact
    /// identity, even when they run from distinct worktree directories. The
    /// existing content key still includes the compiler fingerprint, worker
    /// context, bundled source hash, host target, and semantic environment.
    /// Test and CLI artifacts retain separate filename/layout namespaces.
    static func cacheDirectory(currentDirectoryPath: String, environment: [String: String]) -> URL {
        let current = URL(fileURLWithPath: currentDirectoryPath, isDirectory: true)
        if let override = environment["KSWIFTK_STDLIB_CACHE_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true, relativeTo: current).standardizedFileURL
        }
        return current.appendingPathComponent(".build", isDirectory: true)
    }

    static func resolveOrBuildArtifact(
        buildDirectory: URL,
        contentKey: String,
        fileManager fm: FileManager = .default,
        builder: (_ outputBase: String) throws -> String
    ) throws -> String {
        try fm.createDirectory(at: buildDirectory, withIntermediateDirectories: true)

        let artifactURL = buildDirectory.appendingPathComponent("kswiftk-test-stdlib-cache-\(contentKey).kklib")
        let artifactPath = artifactURL.path
        let lockPath = artifactPath + ".lock"

        let lockFd = lockPath.withCString { path in
            open(path, O_CREAT | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        }
        guard lockFd >= 0 else {
            throw TestStdlibCacheError.lockFileCreateFailed(lockPath, errno)
        }
        defer {
            _ = flock(lockFd, LOCK_UN)
            close(lockFd)
        }
        guard flock(lockFd, LOCK_EX) == 0 else {
            throw TestStdlibCacheError.lockFailed(lockPath, errno)
        }

        cleanupStaleStaging(
            buildDirectory: buildDirectory,
            olderThan: Date().addingTimeInterval(-3600),
            fileManager: fm
        )

        if fm.fileExists(atPath: artifactPath) {
            return artifactPath
        }

        // A child worker can briefly survive a killed parent after its lock is
        // released. Never let the next attempt delete or reuse that path.
        let buildingBase = artifactPath + ".building-\(getpid())-\(UUID().uuidString)"
        let stageLockPath = buildingBase + ".lock"
        let stageFd = stageLockPath.withCString { path in
            open(path, O_CREAT | O_EXCL | O_RDWR | O_NOFOLLOW, S_IRUSR | S_IWUSR)
        }
        guard stageFd >= 0 else { throw TestStdlibCacheError.lockFileCreateFailed(stageLockPath, errno) }
        defer {
            _ = flock(stageFd, LOCK_UN)
            close(stageFd)
        }
        guard flock(stageFd, LOCK_SH) == 0 else { throw TestStdlibCacheError.lockFailed(stageLockPath, errno) }

        let builtPath = try builder(buildingBase)
        guard fm.fileExists(atPath: builtPath) else {
            throw TestStdlibCacheError.artifactMissing(builtPath)
        }
        try fm.moveItem(atPath: builtPath, toPath: artifactPath)
        try? fm.removeItem(atPath: stageLockPath)
        return artifactPath
    }

    static func cleanupStaleStaging(
        buildDirectory: URL,
        olderThan cutoff: Date,
        fileManager fm: FileManager = .default
    ) {
        guard let entries = try? fm.contentsOfDirectory(atPath: buildDirectory.path) else { return }
        for entry in entries where entry.hasPrefix("kswiftk-test-stdlib-cache-")
            && entry.contains(".kklib.building-") && entry.hasSuffix(".lock") {
            let lockPath = buildDirectory.appendingPathComponent(entry).path
            guard let attrs = try? fm.attributesOfItem(atPath: lockPath),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date, modified < cutoff else { continue }
            let fd = lockPath.withCString { open($0, O_RDWR | O_NOFOLLOW) }
            guard fd >= 0 else { continue }
            if flock(fd, LOCK_EX | LOCK_NB) == 0 {
                let base = String(lockPath.dropLast(".lock".count))
                try? fm.removeItem(atPath: base + ".kklib")
                _ = flock(fd, LOCK_UN)
            }
            close(fd)
        }
    }

    static func contentKey(
        manifestHash: String, compilerFingerprint: String?, failureDetail: String? = nil,
        recipe: ProducerRecipe = .sharedDefault
    ) throws -> String {
        guard let compilerFingerprint, !compilerFingerprint.isEmpty else {
            throw TestStdlibCacheError.compilerFingerprintUnavailable(failureDetail)
        }
        let key = StableFNV1a64.hex("\(manifestHash)|\(compilerFingerprint)")
        // Separate namespace: the exact fixed full/host/O0/no-prelink
        // regression-fixture recipe is not the default producer.
        return recipe == .ordinaryFixture ? "ordinary-fixture-v1-" + key : key
    }

    /// Locate the image containing this module, which SwiftPM statically links
    /// alongside CompilerCore and CompilerBackend in both aggregate and per-target
    /// test products. Under swiftpm-testing-helper, Bundle.main identifies the
    /// toolchain helper instead; searching .build can select an unrelated, stale
    /// product when multiple layouts or configurations coexist.
    static func currentCompilerImageURL() -> URL? {
        #if canImport(Darwin)
        let anchor: @convention(c) () -> Void = testStdlibCacheImageAnchor
        var info = Dl_info()
        guard dladdr(unsafeBitCast(anchor, to: UnsafeRawPointer.self), &info) != 0,
              let filename = info.dli_fname
        else {
            return nil
        }
        return URL(fileURLWithPath: String(cString: filename)).standardizedFileURL
        #elseif os(Linux)
        return URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath()
        #else
        return nil
        #endif
    }

    static func fullImageFingerprint(imageURL: URL?, context: String?) -> String? {
        guard let imageURL, let context, !context.isEmpty,
              let digest = CompilerImageIdentity.stableFileHash(imageURL.path) else { return nil }
        return "loaded-image-v3|\(imageURL.path)|\(digest)|\(context)"
    }
}

#if canImport(Darwin)
@_cdecl("kswiftk_test_stdlib_cache_image_anchor")
private func testStdlibCacheImageAnchor() {}
#endif
