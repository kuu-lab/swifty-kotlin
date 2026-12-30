@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct CodegenRuntimeObjectDiscoveryTests {
    func withScratchLayout(
        configuration: RuntimeBuildConfiguration = .debug,
        _ body: (_ buildDirectory: URL, _ scratchRoot: URL) throws -> Void
    ) throws {
        let fileManager = FileManager.default
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("bug051-\(UUID().uuidString)", isDirectory: true)
        let buildDirectory = scratchRoot
            .appendingPathComponent("x86_64-unknown-linux-gnu", isDirectory: true)
            .appendingPathComponent(configuration.rawValue, isDirectory: true)
            .appendingPathComponent("Runtime.build", isDirectory: true)
        try fileManager.createDirectory(at: buildDirectory, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }
        try body(buildDirectory, scratchRoot)
    }

    func writeObject(_ url: URL) throws {
        try Data("\u{7f}ELF".utf8).write(to: url)
    }

    private func canonicalPath(_ path: String) -> String {
        guard let resolved = path.withCString({ realpath($0, nil) }) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    @Test
    func testRuntimeSharedScratchRootIsCheckoutIndependentAndOverridable() throws {
        let home = URL(fileURLWithPath: "/tmp/kswiftk-home", isDirectory: true)
        let defaultRoot = CodegenRuntimeSupport.runtimeSharedScratchRoot(environment: [:], homeDirectory: home)
        #expect(defaultRoot.path.hasPrefix(home.path))
        #expect(defaultRoot.path.hasSuffix("kswiftk/runtime-build"))

        let overridden = CodegenRuntimeSupport.runtimeSharedScratchRoot(
            environment: ["KSWIFTK_RUNTIME_CACHE_DIR": "/tmp/custom-runtime-cache"],
            homeDirectory: home
        )
        #expect(overridden.path == "/tmp/custom-runtime-cache")

        let buildDirectory = try CodegenRuntimeSupport.runtimeBuildDirectory(
            target: TargetTriple.hostDefault(), configuration: .release
        )
        let packageRoot = try CodegenRuntimeSupport.runtimePackageRootURL()
        #expect(!buildDirectory.path.hasPrefix(packageRoot.path + "/"))
    }

    @Test
    func testRuntimeBuildConfigurationIsIncludedInArgumentsPathsAndCacheKeys() throws {
        let target = TargetTriple(
            arch: "arm64",
            vendor: "apple",
            os: "macosx",
            osVersion: nil
        )
        let debugDirectory = try CodegenRuntimeSupport.runtimeBuildDirectory(
            target: target,
            configuration: .debug
        )
        let releaseDirectory = try CodegenRuntimeSupport.runtimeBuildDirectory(
            target: target,
            configuration: .release
        )
        #expect(debugDirectory != releaseDirectory)
        #expect(debugDirectory.path.contains("/debug/"))
        #expect(releaseDirectory.path.contains("/release/"))

        let debugArguments = try CodegenRuntimeSupport.swiftBuildArguments(
            target: target,
            configuration: .debug
        )
        let releaseArguments = try CodegenRuntimeSupport.swiftBuildArguments(
            target: target,
            configuration: .release
        )
        #expect(debugArguments.contains { $0 == "debug" })
        #expect(releaseArguments.contains { $0 == "release" })
        #expect(debugArguments != releaseArguments)

        let debugCacheKey = try CodegenRuntimeSupport.runtimeBuildCacheKey(
            target: target,
            configuration: .debug
        )
        let releaseCacheKey = try CodegenRuntimeSupport.runtimeBuildCacheKey(
            target: target,
            configuration: .release
        )
        #expect(debugCacheKey != releaseCacheKey)
    }

    @Test
    func testRuntimeObjectPathsBuildBothConfigurations() throws {
        let target = TargetTriple.hostDefault()
        for configuration in [RuntimeBuildConfiguration.debug, .release] {
            let paths = try CodegenRuntimeSupport.runtimeObjectPaths(
                target: target,
                configuration: configuration
            )
            #expect(!paths.isEmpty)
            #expect(paths.allSatisfy { FileManager.default.fileExists(atPath: $0) })
            let cacheKey = try CodegenRuntimeSupport.runtimeBuildCacheKey(
                target: target,
                configuration: configuration
            )
            #expect(paths.allSatisfy { $0.contains("/\(cacheKey)/") })
        }
    }

    @Test
    func testDiscoversPerFileObjectsInRuntimeBuildDirectory() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            try writeObject(buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o"))
            try writeObject(buildDirectory.appendingPathComponent("RuntimeBoxing.swift.o"))

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.count == 2)
            #expect(discovered.allSatisfy { $0.hasSuffix(".swift.o") })
        }
    }

    @Test
    func testDirectObjectsPrecedeNestedRuntimeBuildProducts() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let directObject = buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o")
            let nestedObject = buildDirectory
                .appendingPathComponent("Runtime-t.build/Objects-normal/arm64/Runtime.o")
            try FileManager.default.createDirectory(
                at: nestedObject.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try writeObject(directObject)
            try writeObject(nestedObject)

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [canonicalPath(directObject.path)])
        }
    }

    @Test
    func testBuildDirectoryPrecedesScratchRootObjects() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let scratchObject = scratchRoot.appendingPathComponent("ScratchRuntime.o")
            try writeObject(scratchObject)

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [canonicalPath(scratchObject.path)])
        }
    }

    @Test
    func testFallsBackToWholeModuleRuntimeObject() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let debugDirectory = buildDirectory.deletingLastPathComponent()
            let wmoObject = debugDirectory.appendingPathComponent("Runtime.o")
            try writeObject(wmoObject)

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [canonicalPath(wmoObject.path)])
        }
    }

    @Test
    func testIncludesRuntimeABIDependencyObjects() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let runtimeObject = buildDirectory.appendingPathComponent("RuntimeStringHelpers.swift.o")
            try writeObject(runtimeObject)
            let abiDirectory = buildDirectory.deletingLastPathComponent()
                .appendingPathComponent("RuntimeABI.build", isDirectory: true)
            try FileManager.default.createDirectory(at: abiDirectory, withIntermediateDirectories: true)
            let abiObject = abiDirectory.appendingPathComponent("KotlinStringSurrogateEncoding.swift.o")
            try writeObject(abiObject)
            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory, scratchRootDirectory: scratchRoot
            )
            #expect(Set(discovered.map(canonicalPath)) == Set([runtimeObject.path, abiObject.path].map(canonicalPath)))
        }
    }

    @Test
    func testRuntimeABIBuildDirectoryPriorityPrecedesSwiftBuildAndFlatObjects() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let parent = buildDirectory.deletingLastPathComponent()
            let runtimeObject = buildDirectory.appendingPathComponent("Runtime.swift.o")
            let primaryObject = parent.appendingPathComponent("RuntimeABI.build/Primary.swift.o")
            let secondaryObject = parent.appendingPathComponent("RuntimeABI-t.build/Secondary.o")
            let flatObject = parent.appendingPathComponent("RuntimeABI.o")
            for object in [primaryObject, secondaryObject] {
                try FileManager.default.createDirectory(
                    at: object.deletingLastPathComponent(), withIntermediateDirectories: true
                )
            }
            try writeObject(runtimeObject)
            try writeObject(primaryObject)
            try writeObject(secondaryObject)
            try writeObject(flatObject)

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory, scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [
                canonicalPath(runtimeObject.path),
                canonicalPath(primaryObject.path),
            ])
        }
    }

    @Test
    func testRuntimeABISwiftBuildDirectoryPrecedesFlatObjects() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let parent = buildDirectory.deletingLastPathComponent()
            let runtimeObject = buildDirectory.appendingPathComponent("Runtime.swift.o")
            let secondaryObject = parent.appendingPathComponent("RuntimeABI-t.build/Objects-normal/arm64/RuntimeABI.o")
            let flatObject = parent.appendingPathComponent("RuntimeABI.o")
            try FileManager.default.createDirectory(
                at: secondaryObject.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try writeObject(runtimeObject)
            try writeObject(secondaryObject)
            try writeObject(flatObject)

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory, scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [
                canonicalPath(runtimeObject.path),
                canonicalPath(secondaryObject.path),
            ])
        }
    }

    @Test
    func testIncludesWholeModuleRuntimeABIDependency() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let directory = buildDirectory.deletingLastPathComponent()
            let runtimeObject = directory.appendingPathComponent("Runtime.o")
            let abiObject = directory.appendingPathComponent("RuntimeABI.o")
            try writeObject(runtimeObject)
            try writeObject(abiObject)
            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory, scratchRootDirectory: scratchRoot
            )
            #expect(Set(discovered.map(canonicalPath)) == Set([runtimeObject.path, abiObject.path].map(canonicalPath)))
        }
    }

    @Test
    func testIncludesRuntimeABIDependencyInSwiftBuildLayout() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let directory = buildDirectory.deletingLastPathComponent()
            let runtimeDirectory = directory.appendingPathComponent("Runtime-t.build/Objects-normal/arm64")
            let abiDirectory = directory.appendingPathComponent("RuntimeABI-t.build/Objects-normal/arm64")
            try FileManager.default.createDirectory(at: runtimeDirectory, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: abiDirectory, withIntermediateDirectories: true)
            let runtimeObject = runtimeDirectory.appendingPathComponent("Runtime.o")
            let abiObject = abiDirectory.appendingPathComponent("RuntimeABI.o")
            try writeObject(runtimeObject)
            try writeObject(abiObject)
            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory, scratchRootDirectory: scratchRoot
            )
            #expect(Set(discovered.map(canonicalPath)) == Set([runtimeObject.path, abiObject.path].map(canonicalPath)))
        }
    }

    @Test
    func testPrefersPerFileObjectsOverWholeModuleFallback() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            try writeObject(buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o"))
            let debugDirectory = buildDirectory.deletingLastPathComponent()
            try writeObject(debugDirectory.appendingPathComponent("Runtime.o"))

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [
                canonicalPath(buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o").path),
            ])
        }
    }

    @Test
    func testIgnoresModulesAstWrapperAndUnrelatedObjects() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let debugDirectory = buildDirectory.deletingLastPathComponent()
            let modulesDirectory = debugDirectory.appendingPathComponent("Modules", isDirectory: true)
            try FileManager.default.createDirectory(at: modulesDirectory, withIntermediateDirectories: true)
            try writeObject(modulesDirectory.appendingPathComponent("Runtime.o"))
            try writeObject(debugDirectory.appendingPathComponent("RuntimeABI.o"))

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.isEmpty)
        }
    }

    @Test
    func testFallsBackToWholeModuleRuntimeSwiftObject() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let debugDirectory = buildDirectory.deletingLastPathComponent()
            let wmoObject = debugDirectory.appendingPathComponent("Runtime.swift.o")
            try writeObject(wmoObject)

            let discovered = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory,
                scratchRootDirectory: scratchRoot
            )

            #expect(discovered.map(canonicalPath) == [canonicalPath(wmoObject.path)])
        }
    }

    @Test
    func testObjectsWithoutManifestAreNotACacheHit() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            try writeObject(buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o"))
            let manifestURL = scratchRoot.appendingPathComponent("objects-debug.manifest")

            let validated = CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(
                manifestURL: manifestURL
            )

            #expect(validated.isEmpty)
        }
    }

    @Test
    func testManifestRoundTripValidatesExistingObjects() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let first = buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o")
            let second = buildDirectory.appendingPathComponent("RuntimeSequence.swift.o")
            try writeObject(first)
            try writeObject(second)
            let manifestURL = scratchRoot.appendingPathComponent("objects-debug.manifest")

            try CodegenRuntimeSupport.writeRuntimeObjectsManifest(
                [first.path, second.path],
                to: manifestURL
            )
            let validated = CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(
                manifestURL: manifestURL
            )

            #expect(validated == [canonicalPath(first.path), canonicalPath(second.path)])
        }
    }

    @Test
    func testManifestListingMissingObjectIsStale() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let survivor = buildDirectory.appendingPathComponent("RuntimeArrayBasics.swift.o")
            let removed = buildDirectory.appendingPathComponent("RuntimeSequence.swift.o")
            try writeObject(survivor)
            try writeObject(removed)
            let manifestURL = scratchRoot.appendingPathComponent("objects-debug.manifest")

            try CodegenRuntimeSupport.writeRuntimeObjectsManifest(
                [survivor.path, removed.path],
                to: manifestURL
            )
            try FileManager.default.removeItem(at: removed)
            let validated = CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(
                manifestURL: manifestURL
            )

            #expect(validated.isEmpty)
        }
    }

    @Test
    func testEmptyManifestIsACacheMiss() throws {
        try withScratchLayout { _, scratchRoot in
            let manifestURL = scratchRoot.appendingPathComponent("objects-debug.manifest")
            try CodegenRuntimeSupport.writeRuntimeObjectsManifest([], to: manifestURL)

            let validated = CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(
                manifestURL: manifestURL
            )

            #expect(validated.isEmpty)
        }
    }

    @Test
    func testRuntimeBuildTimeoutDefaultsWhenEnvironmentVariableIsAbsent() {
        let timeout = CodegenRuntimeSupport.runtimeBuildTimeoutSeconds(environment: [:])
        #expect(timeout == 600)
    }

    @Test
    func testRuntimeBuildTimeoutUsesEnvironmentVariableOverride() {
        let timeout = CodegenRuntimeSupport.runtimeBuildTimeoutSeconds(
            environment: ["KSWIFTK_RUNTIME_BUILD_TIMEOUT": "900"]
        )
        #expect(timeout == 900)
    }

    @Test(arguments: ["not-a-number", "0", "-5", "", "inf", "nan"])
    func testRuntimeBuildTimeoutIgnoresInvalidOverride(rawValue: String) {
        let timeout = CodegenRuntimeSupport.runtimeBuildTimeoutSeconds(
            environment: ["KSWIFTK_RUNTIME_BUILD_TIMEOUT": rawValue]
        )
        #expect(timeout == 600)
    }

    func makeFakeRuntimePackageRoot(
        manifest: String = """
        // swift-tools-version: 6.2
        import PackageDescription
        let package = Package(name: "KSwiftK")
        """
    ) throws -> URL {
        let fileManager = FileManager.default
        let root = fileManager.temporaryDirectory
            .appendingPathComponent("kuu788-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        try manifest.write(
            to: root.appendingPathComponent("Package.swift"),
            atomically: true,
            encoding: .utf8
        )
        for component in ["Sources/Runtime", "Sources/RuntimeABI", "Sources/RuntimeCAtomics", "Sources/CSQLite"] {
            try fileManager.createDirectory(
                at: root.appendingPathComponent(component, isDirectory: true),
                withIntermediateDirectories: true
            )
        }
        return root
    }

    @Test
    func testPackageRootSearchStartsAreCompilerOwned() {
        let fakeExecutable = URL(fileURLWithPath: "/opt/kswiftk/bin/kswiftc")
        let starts = CodegenRuntimeSupport.runtimePackageRootSearchStarts(
            executableURL: fakeExecutable
        )
        #expect(starts.map { $0.origin } == [.executable, .buildTimeSource])
        #expect(starts.map { $0.url } == [
            fakeExecutable.deletingLastPathComponent(),
            CodegenRuntimeSupport.runtimeSourceCheckoutRootURL,
        ])
    }

    @Test
    func testPackageRootResolvesToVerifiedCompilerOwnedCheckout() throws {
        let root = try CodegenRuntimeSupport.runtimePackageRootURL(environment: [:])
        #expect(CodegenRuntimeSupport.runtimePackageRootRejection(root) == nil)
        #expect(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Sources/Runtime").path
            )
        )
    }

    @Test
    func testOverridePackageRootIsAcceptedWhenVerified() throws {
        let root = try makeFakeRuntimePackageRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        for overridePath in [root.path, root.appendingPathComponent("Sources/Runtime").path] {
            let resolved = try CodegenRuntimeSupport.runtimePackageRootURL(
                environment: ["KSWIFTK_PACKAGE_ROOT": overridePath]
            )
            #expect(canonicalPath(resolved.path) == canonicalPath(root.path))
        }
    }

    @Test
    func testOverridePackageRootRejectsNonKSwiftKManifest() throws {
        let root = try makeFakeRuntimePackageRoot(
            manifest: """
            // swift-tools-version: 6.2
            import PackageDescription
            let package = Package(name: "DefinitelyNotKSwiftK")
            """
        )
        defer { try? FileManager.default.removeItem(at: root) }

        #expect(throws: CodegenRuntimeSupportError.self) {
            try CodegenRuntimeSupport.runtimePackageRootURL(
                environment: ["KSWIFTK_PACKAGE_ROOT": root.path]
            )
        }
    }

    @Test
    func testOverridePackageRootRejectsWorldWritableTree() throws {
        let root = try makeFakeRuntimePackageRoot()
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: root.path
            )
            try? FileManager.default.removeItem(at: root)
        }
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o777],
            ofItemAtPath: root.path
        )

        #expect(throws: CodegenRuntimeSupportError.self) {
            try CodegenRuntimeSupport.runtimePackageRootURL(
                environment: ["KSWIFTK_PACKAGE_ROOT": root.path]
            )
        }
    }

    @Test
    func testOverridePackageRootRejectsMissingRuntimeSources() throws {
        let root = try makeFakeRuntimePackageRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.removeItem(
            at: root.appendingPathComponent("Sources/Runtime", isDirectory: true)
        )

        #expect(throws: CodegenRuntimeSupportError.self) {
            try CodegenRuntimeSupport.runtimePackageRootURL(
                environment: ["KSWIFTK_PACKAGE_ROOT": root.path]
            )
        }
    }

    @Test
    func testOverridePackageRootRejectsPathWithoutManifest() throws {
        let empty = FileManager.default.temporaryDirectory
            .appendingPathComponent("kuu788-empty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }

        #expect(throws: CodegenRuntimeSupportError.self) {
            try CodegenRuntimeSupport.runtimePackageRootURL(
                environment: ["KSWIFTK_PACKAGE_ROOT": empty.path]
            )
        }
    }

    @Test
    func testWorkingDirectoryManifestIsNotEvaluated() throws {
        let fileManager = FileManager.default
        let fakeRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: fakeRoot) }

        let original = fileManager.currentDirectoryPath
        _ = fileManager.changeCurrentDirectoryPath(fakeRoot.path)
        defer { _ = fileManager.changeCurrentDirectoryPath(original) }

        let resolved = try CodegenRuntimeSupport.runtimePackageRootURL(environment: [:])
        #expect(resolved.standardizedFileURL != fakeRoot.standardizedFileURL)
    }

    @Test
    func testRuntimeBuildJobsDefaultKeepsOriginalArguments() throws {
        let scratch = URL(fileURLWithPath: "/tmp/runtime-jobs-test")
        let expected = [
            "build", "-c", "release", "--target", "Runtime",
            "--disable-code-coverage", "--scratch-path", scratch.path,
        ]
        for environment in [
            [:],
            ["SWIFT_BUILD_SYSTEM": "native", "SWIFT_TEST_BUILD_JOBS": "1",
             "SWIFT_BUILD_JOBS": "1", "SWIFT_FRONTEND_THREADS": "1"],
        ] {
            let arguments = try CodegenRuntimeSupport.swiftBuildArguments(
                target: .hostDefault(), configuration: .release,
                scratchDirectory: scratch, environment: environment
            )
            #expect(arguments == expected)
        }
    }

    @Test(arguments: ["1", "2", "16", "2147483647"])
    func testRuntimeBuildJobsCapsDriverAndFrontend(count: String) throws {
        let scratch = URL(fileURLWithPath: "/tmp/runtime-jobs-test")
        let environment = [
            "SWIFT_BUILD_SYSTEM": "native", "SWIFT_TEST_BUILD_JOBS": "8",
            "SWIFT_BUILD_JOBS": "8", "SWIFT_FRONTEND_THREADS": "8",
            "KSWIFTK_RUNTIME_BUILD_JOBS": count,
        ]
        let host = TargetTriple.hostDefault()
        let target = host.os == "macosx"
            ? TargetTriple(arch: "x86_64", vendor: "unknown", os: "linux-gnu", osVersion: nil)
            : TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        for configuration in [RuntimeBuildConfiguration.debug, .release] {
            let arguments = try CodegenRuntimeSupport.swiftBuildArguments(
                target: target, configuration: configuration,
                scratchDirectory: scratch, environment: environment
            )
            #expect(arguments == [
                "build", "-c", configuration.rawValue, "--target", "Runtime",
                "--disable-code-coverage", "--scratch-path", scratch.path,
                "--triple", CodegenRuntimeSupport.targetTripleString(target),
                "--build-system", "native", "-j", count,
                "-Xswiftc", "-num-threads", "-Xswiftc", count,
            ])
        }
    }

    @Test(arguments: ["", "0", "-1", "+2", "01", " 2", "2 ", "2.0", "１２", "2147483648", "1e3"])
    func testRuntimeBuildJobsRejectsInvalidOverride(rawValue: String) {
        #expect(throws: CodegenRuntimeSupportError.self) {
            try CodegenRuntimeSupport.swiftBuildArguments(
                target: .hostDefault(), configuration: .release,
                scratchDirectory: URL(fileURLWithPath: "/tmp/runtime-jobs-test"),
                environment: ["SWIFT_BUILD_SYSTEM": "native", "KSWIFTK_RUNTIME_BUILD_JOBS": rawValue]
            )
        }
    }

    @Test(arguments: [nil, "", "swiftbuild", "unknown"] as [String?])
    func testRuntimeBuildJobsRequiresExplicitNative(engine: String?) {
        var environment = ["KSWIFTK_RUNTIME_BUILD_JOBS": "2"]
        environment["SWIFT_BUILD_SYSTEM"] = engine
        #expect(throws: CodegenRuntimeSupportError.self) {
            try CodegenRuntimeSupport.swiftBuildArguments(
                target: .hostDefault(), configuration: .release,
                scratchDirectory: URL(fileURLWithPath: "/tmp/runtime-jobs-test"),
                environment: environment
            )
        }
    }

    @Test
    func testRuntimeBuildDoesNotDisableSandbox() throws {
        let arguments = try CodegenRuntimeSupport.swiftBuildArguments(
            target: .hostDefault(),
            configuration: .release
        )
        #expect(!arguments.contains("--disable-sandbox"))
    }

    @Test
    func testRuntimeSourceFingerprintPersistsAcrossCallsAndTracksContent() throws {
        let fileManager = FileManager.default
        let packageRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: packageRoot) }
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("runtimefp-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }

        let runtimeFile = packageRoot
            .appendingPathComponent("Sources/Runtime/RuntimeArrayBasics.swift")
        let abiFile = packageRoot
            .appendingPathComponent("Sources/RuntimeABI/RuntimeABIStubs.swift")
        try "func runtimeA() {}".write(to: runtimeFile, atomically: true, encoding: .utf8)
        try "func abiB() {}".write(to: abiFile, atomically: true, encoding: .utf8)

        let first = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(fileManager.fileExists(
            atPath: scratchRoot.appendingPathComponent("source-fingerprints.json").path
        ))

        let second = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(second == first)

        try "func runtimeA() { print(1) }".write(
            to: runtimeFile, atomically: true, encoding: .utf8
        )
        let edited = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(edited != first)

        try fileManager.setAttributes(
            [.modificationDate: Date()], ofItemAtPath: runtimeFile.path
        )
        let retouched = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(retouched == edited)
    }

    @Test
    func testStreamingRuntimeFingerprintMatchesLegacyDecodedBytes() throws {
        let fileManager = FileManager.default
        let packageRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: packageRoot) }
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("runtimefp-stream-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }

        let files: [(String, Data)] = [
            ("Runtime/a.swift", Data([0x61, 0x00, 0xff, 0xe2, 0x82])),
            ("Runtime/z.swift", Data("e\u{301}\r\né".utf8)),
            ("RuntimeABI/empty.swift", Data()),
            ("RuntimeABI/invalid.swift", Data([0xf0, 0x9f, 0x92])),
        ]
        // Write in reverse order: the signature and payload use sorted paths.
        for (relativePath, data) in files.reversed() {
            try data.write(to: packageRoot.appendingPathComponent("Sources/" + relativePath))
        }
        let legacyPayload = files.reduce(into: "") { payload, file in
            payload.append(file.0)
            payload.append("\u{0}")
            payload.append(String(decoding: file.1, as: UTF8.self))
            payload.append("\u{1}")
        }
        #expect(try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        ) == CodegenRuntimeSupport.stableFNV1a64Hex(legacyPayload))
    }

    @Test
    func testPersistedRuntimeFingerprintHitReadsNoFileContents() throws {
        let fileManager = FileManager.default
        let packageRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: packageRoot) }
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("runtimefp-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }

        let runtimeFile = packageRoot
            .appendingPathComponent("Sources/Runtime/RuntimeArrayBasics.swift")
        try "func runtimeA() {}".write(to: runtimeFile, atomically: true, encoding: .utf8)

        let first = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )

        try fileManager.setAttributes(
            [.posixPermissions: 0o000], ofItemAtPath: runtimeFile.path
        )
        defer {
            try? fileManager.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: runtimeFile.path
            )
        }

        let second = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(second == first)
    }
}

extension CodegenRuntimeObjectDiscoveryTests {
    @Test(arguments: ["Package.swift", "Sources", "Package@swift-6.3.swift"])
    func rejectsGroupWritableRuntimeBuildInputs(relativePath: String) throws {
        let root = try makeFakeRuntimePackageRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let item = root.appendingPathComponent(relativePath)
        if relativePath.hasPrefix("Package@") {
            try FileManager.default.copyItem(at: root.appendingPathComponent("Package.swift"), to: item)
        }
        #expect(CodegenRuntimeSupport.runtimePackageRootRejection(root) == nil)
        let mode = relativePath == "Sources" ? 0o775 : 0o664
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: item.path)
        #expect(CodegenRuntimeSupport.runtimePackageRootRejection(root)?.contains(relativePath) == true)
    }
}
