@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct DiffStdlibCacheIdentityTests {
    @Test
    func compilerFingerprintIncludesLeanBeforeFirstCompilation() throws {
        let initial = try #require(DiffStdlibCache.currentFingerprint())
        let executable = try #require(Bundle.main.executableURL?.path)
        let libraries = try #require(DiffLoadedLibraries.current(excluding: executable))
        let hasLeanParser = libraries.contains { path, _ in
            path.hasSuffix("/liblean_parser.dylib") || path.hasSuffix("/liblean_parser.so")
        }
        let libraryNames = libraries.map { URL(fileURLWithPath: $0.0).lastPathComponent }
        #expect(hasLeanParser, "Loaded library names: \(libraryNames.joined(separator: ", "))")
        let plan = try #require(LeanGCRootFramePlanner.slots(parameterIndices: [], expressionIDs: [0]))
        #expect(plan.expressionSlots == [0])
        #expect(DiffStdlibCache.currentFingerprint() == initial)
    }

    @Test
    func linuxMappingsIncludeOnlyFileBackedExecutableCode() {
        let maps = """
        1000-2000 r--p 00000000 00:00 1 /tmp/mapped data
        2000-3000 r-xp 00001000 00:00 1 /tmp/lib with spaces.so
        3000-4000 r-xp 00000000 00:00 0 [vdso]
        4000-5000 r-xp 00000000 00:00 2 /tmp/old.so (deleted)
        """
        #expect(DiffLoadedLibraries.linuxMappedPaths(maps) == [
            "/tmp/lib with spaces.so", "/tmp/old.so (deleted)",
        ])
    }

    @Test
    func linuxMappingsAcceptKernelPaddingAndKeepTheWholePath() {
        let paths = [
            "/opt/z lib.so",
            "/tmp/日本語\tlib  name.so  ",
            "/opt/z lib.so",
            "/tmp/old.so (deleted)",
            "/tmp/newline\\012lib.so",
        ]
        let maps = [
            "",
            "7f6199f08000-7f619a05d000 r-xp 00026000 08:01 1234           \(paths[0])",
            "3000-4000\t--xs\t00000000\t00:00\t7\t  \(paths[1])",
            "4000-5000 r-xp 00001000 00:00 1 \(paths[2])",
            "5000-6000 r-xp 00000000 00:00 2    \(paths[3])",
            "",
            "6000-7000 r-xp 00000000 00:00 3 \(paths[4])",
        ].joined(separator: "\n")

        #expect(DiffLoadedLibraries.linuxMappedPaths(maps) == paths)
    }

    @Test
    func linuxMappingsSkipIncompleteAndNonExecutableRecords() {
        let maps = """
        1000-2000 r-xp 00000000 00:00 /tmp/missing-inode.so
        2000-3000 r-xp 00000000 00:00 1
        3000-4000 r--p 00000000 00:00 1 /tmp/x-in-path-only.so
        4000-5000 rw-p 00000000 00:00 1 /tmp/no-execute.so
        5000-6000 r-xp 00000000 00:00 1 relative/path.so
        6000-7000 r-xp 00000000 00:00 1 [anon: /tmp/lib.so]
        """

        #expect(DiffLoadedLibraries.linuxMappedPaths(maps).isEmpty)
        #expect(DiffLoadedLibraries.linuxMappedPaths("").isEmpty)
        #expect(DiffLoadedLibraries.linuxMappedPaths("\n\n").isEmpty)
    }

    @Test
    func linuxMappingsReturnAllRangesForDenseInput() {
        let maps = String(repeating: "a x b c d /\n", count: 256)
        #expect(DiffLoadedLibraries.linuxMappedPaths(maps) == Array(repeating: "/", count: 256))
    }

    @Test
    func identityChangesWithCompilerSourcesDependenciesAndEnvironment() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let compiler = directory.appendingPathComponent("kswiftc")
        try Data("binary-a".utf8).write(to: compiler)
        let fixedDate = Date(timeIntervalSince1970: 1_600_000_000)
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: compiler.path)

        func fingerprint(
            sources: String = "source-a",
            dependencies: [(String, String)] = [("llvm", "library-a")],
            environment: [String: String] = ["A": "1", "B": "2"]
        ) throws -> String {
            try #require(DiffStdlibCache.fingerprint(
                executable: compiler.path, sources: sources, dependencies: dependencies,
                environment: environment, operatingSystem: "test-os"
            ))
        }

        let initial = try fingerprint()
        #expect(try fingerprint(environment: ["B": "2", "A": "1"]) == initial)
        #expect(try fingerprint(sources: "source-b") != initial)
        #expect(try fingerprint(dependencies: [("llvm", "library-b")]) != initial)
        #expect(try fingerprint(environment: ["A": "1", "B": "3"]) != initial)
        try Data("binary-b".utf8).write(to: compiler)
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: compiler.path)
        #expect(try fingerprint() != initial)
        try FileManager.default.removeItem(at: compiler)
        #expect(DiffStdlibCache.fingerprint(
            executable: compiler.path, sources: "source-a", dependencies: [],
            environment: [:], operatingSystem: "test-os"
        ) == nil)
    }

    @Test
    func relevantEnvironmentIgnoresTransientCIAndDiffVariables() {
        let base: [String: String] = [
            "KSWIFTK_KIR_VERIFY": "1",
            "KSWIFTK_LLVM_DYLIB": "/opt/llvm/lib/libLLVM.dylib",
            "LD_LIBRARY_PATH": "/opt/llvm/lib",
            "GITHUB_OUTPUT": "/tmp/step-1/output",
            "GITHUB_STATE": "/tmp/step-1/state",
            "DIFF_REPORT": "/tmp/report-1.tsv",
            "DIFF_STDLIB_COMPILE_TIMEOUT": "1800",
            "KSWIFTK_STDLIB_CACHE_DIR": "/tmp/cache-1",
            "KSWIFTK_STDLIB_JOBS": "4",
            "TMPDIR": "/tmp/run-1",
        ]
        let nextStep: [String: String] = [
            "KSWIFTK_KIR_VERIFY": "1",
            "KSWIFTK_LLVM_DYLIB": "/opt/llvm/lib/libLLVM.dylib",
            "LD_LIBRARY_PATH": "/opt/llvm/lib",
            "GITHUB_OUTPUT": "/tmp/step-2/output",
            "GITHUB_STATE": "/tmp/step-2/state",
            "DIFF_REPORT": "/tmp/report-2.tsv",
            "DIFF_STDLIB_COMPILE_TIMEOUT": "600",
            "KSWIFTK_STDLIB_CACHE_DIR": "/tmp/cache-2",
            "KSWIFTK_STDLIB_JOBS": "8",
            "TMPDIR": "/tmp/run-2",
        ]
        #expect(
            DiffStdlibCache.relevantEnvironment(from: base)
                == DiffStdlibCache.relevantEnvironment(from: nextStep)
        )
        var changedCompilerFlag = nextStep
        changedCompilerFlag["KSWIFTK_KIR_VERIFY"] = "0"
        #expect(
            DiffStdlibCache.relevantEnvironment(from: base)
                != DiffStdlibCache.relevantEnvironment(from: changedCompilerFlag)
        )
    }

    @Test
    func testStdlibEnvironmentIgnoresCIAndShardingNoise() {
        let base: [String: String] = [
            "KSWIFTK_KIR_VERIFY": "1",
            "KSWIFTK_LLVM_DYLIB": "/opt/llvm/lib/libLLVM.so",
            "LD_LIBRARY_PATH": "/opt/llvm/lib",
            "GITHUB_JOB": "build-debug-tests",
            "RUNNER_NAME": "runner-a",
            "KSWIFTK_GOLDEN_SHARD_INDEX": "0",
            "KSWIFTK_TEST_STDLIB_PROVENANCE": "/tmp/provenance-a",
        ]
        let nextJob: [String: String] = [
            "KSWIFTK_KIR_VERIFY": "1",
            "KSWIFTK_LLVM_DYLIB": "/opt/llvm/lib/libLLVM.so",
            "LD_LIBRARY_PATH": "/opt/llvm/lib",
            "GITHUB_JOB": "verify-core",
            "RUNNER_NAME": "runner-b",
            "KSWIFTK_GOLDEN_SHARD_INDEX": "7",
            "KSWIFTK_TEST_STDLIB_PROVENANCE": "/tmp/provenance-b",
        ]
        #expect(
            TestStdlibCompilerIdentity.environmentFingerprint(base)
                == TestStdlibCompilerIdentity.environmentFingerprint(nextJob)
        )
        var changedCompilerFlag = nextJob
        changedCompilerFlag["KSWIFTK_KIR_VERIFY"] = "0"
        #expect(
            TestStdlibCompilerIdentity.environmentFingerprint(base)
                != TestStdlibCompilerIdentity.environmentFingerprint(changedCompilerFlag)
        )
    }

    @Test
    func llvmIdentityUsesFileContents() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("libLLVM")
        try Data("llvm-a".utf8).write(to: library)
        let fixedDate = Date(timeIntervalSince1970: 1_600_000_000)
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: library.path)
        func identity() throws -> String {
            let value = try #require(DiffStdlibCache.dependencyIdentity(path: library.path))
            return "\(value.0)=\(value.1)"
        }
        let initial = try identity()
        try Data("llvm-b".utf8).write(to: library)
        try FileManager.default.setAttributes([.modificationDate: fixedDate], ofItemAtPath: library.path)
        #expect(try identity() != initial)
        try FileManager.default.removeItem(at: library)
        #expect(DiffStdlibCache.dependencyIdentity(path: library.path) == nil)
    }

    @Test
    func bundledSourceIdentityUsesActualResourceContents() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let stdlib = root.appendingPathComponent("Stdlib")
        try FileManager.default.createDirectory(at: stdlib, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = stdlib.appendingPathComponent("sample.kt")
        try Data("fun a() = 1".utf8).write(to: file)
        let first = try #require(try BundledStdlib.sourceFingerprint(resourcePath: root.path))
        try Data("fun a() = 2".utf8).write(to: file)
        let changed = try #require(try BundledStdlib.sourceFingerprint(resourcePath: root.path))
        #expect(first != changed)
        try FileManager.default.removeItem(at: file)
        #expect(try BundledStdlib.sourceFingerprint(resourcePath: root.path) == nil)
    }

    @Test
    func integritySealRejectsModifiedMissingAddedAndSymlinkedFiles() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let object = root.appendingPathComponent("stdlib.o")
        try Data("object-a".utf8).write(to: object)
        try DiffStdlibCache.sealArtifact(at: root.path)
        #expect(DiffStdlibCache.isIntactArtifact(at: root.path))
        try Data("object-b".utf8).write(to: object)
        #expect(!DiffStdlibCache.isIntactArtifact(at: root.path))
        try Data("object-a".utf8).write(to: object)
        #expect(DiffStdlibCache.isIntactArtifact(at: root.path))
        let extra = root.appendingPathComponent("extra")
        try Data("extra".utf8).write(to: extra)
        #expect(!DiffStdlibCache.isIntactArtifact(at: root.path))
        try FileManager.default.removeItem(at: extra)
        try FileManager.default.removeItem(at: object)
        #expect(!DiffStdlibCache.isIntactArtifact(at: root.path))
        try FileManager.default.createSymbolicLink(at: object, withDestinationURL: extra)
        #expect(!DiffStdlibCache.isIntactArtifact(at: root.path))
    }
}
