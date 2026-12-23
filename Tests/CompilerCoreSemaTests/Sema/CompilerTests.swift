#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CompilerOptionsTests {
    // MARK: - TargetTriple

    @Test func testTargetTripleInit() {
        let triple = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: "14.0")
        #expect(triple.arch == "arm64")
        #expect(triple.vendor == "apple")
        #expect(triple.os == "macosx")
        #expect(triple.osVersion == "14.0")
    }

    @Test func testTargetTripleEquatable() {
        let t1 = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        let t2 = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        let t3 = TargetTriple(arch: "x86_64", vendor: "apple", os: "macosx", osVersion: nil)
        #expect(t1 == t2)
        #expect(t1 != t3)
    }

    // MARK: - CompilerOptions init

    @Test func testCompilerOptionsDefaultValues() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: ["/a.kt"],
            outputPath: "/out",
            emit: .executable,
            target: defaultTargetTriple()
        )
        #expect(opts.moduleName == "Test")
        #expect(opts.inputs == ["/a.kt"])
        #expect(opts.outputPath == "/out")
        #expect(opts.emit == .executable)
        #expect(opts.searchPaths.isEmpty)
        #expect(opts.libraryPaths.isEmpty)
        #expect(opts.linkLibraries.isEmpty)
        #expect(opts.optLevel == .O0)
        #expect(!(opts.debugInfo))
        #expect(opts.frontendFlags.isEmpty)
        #expect(opts.irFlags.isEmpty)
        #expect(opts.runtimeFlags.isEmpty)
        #expect(opts.incrementalCachePath == nil)
    }

    @Test func testCompilerOptionsWithAllFields() {
        let opts = CompilerOptions(
            moduleName: "MyMod",
            inputs: ["/a.kt", "/b.kt"],
            outputPath: "/out/bin",
            emit: .object,
            searchPaths: ["/lib"],
            libraryPaths: ["/ext"],
            linkLibraries: ["runtime"],
            target: TargetTriple(arch: "x86_64", vendor: "unknown", os: "linux-gnu", osVersion: nil),
            optLevel: .O2,
            debugInfo: true,
            frontendFlags: ["jobs=4"],
            irFlags: ["opt-passes"],
            runtimeFlags: ["gc=conservative"],
            includeStdlib: false,
            incrementalCachePath: "/cache"
        )
        #expect(opts.moduleName == "MyMod")
        #expect(opts.inputs.count == 2)
        #expect(opts.emit == .object)
        #expect(opts.searchPaths == ["/lib"])
        #expect(opts.libraryPaths == ["/ext"])
        #expect(opts.linkLibraries == ["runtime"])
        #expect(opts.optLevel == .O2)
        #expect(opts.debugInfo)
        #expect(opts.frontendFlags == ["jobs=4"])
        #expect(opts.irFlags == ["opt-passes"])
        #expect(opts.runtimeFlags == ["gc=conservative"])
        #expect(opts.incrementalCachePath == "/cache")
        #expect(!(opts.includeNonPublicReflectionMetadata))
    }

    @Test func testCompilerOptionsRuntimeMetadataVisibilityFlag() {
        let opts = CompilerOptions(
            moduleName: "MyMod",
            inputs: ["/a.kt"],
            outputPath: "/out/bin",
            emit: .object,
            target: defaultTargetTriple(),
            runtimeFlags: ["reflection-metadata=all"],
            includeStdlib: false
        )

        #expect(opts.includeNonPublicReflectionMetadata)
    }

    @Test func testCompilerOptionsEquatable() {
        let opts1 = CompilerOptions(
            moduleName: "A",
            inputs: ["/a.kt"],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let opts2 = CompilerOptions(
            moduleName: "A",
            inputs: ["/a.kt"],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        let opts3 = CompilerOptions(
            moduleName: "B",
            inputs: ["/a.kt"],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        #expect(opts1 == opts2)
        #expect(opts1 != opts3)
    }

    // MARK: - frontendJobs

    @Test func testFrontendJobsDefaultIsHostBounded() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        #expect(opts.frontendJobs == CompilerOptions.defaultFrontendJobs)
    }

    @Test func testFrontendJobsParsesFromFlag() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["jobs=8"],
            includeStdlib: false
        )
        #expect(opts.frontendJobs == 8)
    }

    @Test func testFrontendJobsIgnoresInvalidValues() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["jobs=0"],
            includeStdlib: false
        )
        // jobs=0 is < 1, so should fall back to the default worker count.
        #expect(opts.frontendJobs == CompilerOptions.defaultFrontendJobs)
    }

    @Test func testFrontendJobsIgnoresNonNumeric() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["jobs=abc"],
            includeStdlib: false
        )
        #expect(opts.frontendJobs == CompilerOptions.defaultFrontendJobs)
    }

    @Test func testFrontendJobsIgnoresUnrelatedFlags() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["sema-cache", "debug-mode"],
            includeStdlib: false
        )
        #expect(opts.frontendJobs == CompilerOptions.defaultFrontendJobs)
    }

    @Test func testFrontendJobsUsesFirstMatch() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["jobs=4", "jobs=8"],
            includeStdlib: false
        )
        #expect(opts.frontendJobs == 4)
    }

    // MARK: - semaParallelEnabled

    @Test func testSemaParallelEnabledFollowsFrontendJobs() {
        func options(_ flags: [String]) -> CompilerOptions {
            CompilerOptions(
                moduleName: "Test",
                inputs: [],
                outputPath: "/out",
                emit: .kirDump,
                target: defaultTargetTriple(),
                frontendFlags: flags,
                includeStdlib: false
            )
        }
        #expect(options(["jobs=4"]).semaParallelEnabled)
        #expect(!options(["jobs=1"]).semaParallelEnabled)
        #expect(!options(["jobs=4", "sema-serial"]).semaParallelEnabled)
        #expect(options(["jobs=4", "sema-parallel"]).semaParallelEnabled)
    }

    // MARK: - lazyThreadSafetyMode

    @Test func testLazyThreadSafetyModeDefaultIsSynchronized() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        #expect(opts.lazyThreadSafetyMode == .synchronized)
    }

    @Test func testLazyThreadSafetyModeNone() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["lazy-thread-safety=NONE"],
            includeStdlib: false
        )
        #expect(opts.lazyThreadSafetyMode == .none)
    }

    @Test func testLazyThreadSafetyModeSynchronized() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["lazy-thread-safety=SYNCHRONIZED"],
            includeStdlib: false
        )
        #expect(opts.lazyThreadSafetyMode == .synchronized)
    }

    @Test func testLazyThreadSafetyModePublication() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["lazy-thread-safety=PUBLICATION"],
            includeStdlib: false
        )
        #expect(opts.lazyThreadSafetyMode == .publication)
    }

    @Test func testLazyThreadSafetyModeIsCaseInsensitive() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["lazy-thread-safety=none"],
            includeStdlib: false
        )
        #expect(opts.lazyThreadSafetyMode == .none)
    }

    @Test func testLazyThreadSafetyModeUnknownValueDefaultsSynchronized() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: ["lazy-thread-safety=UNKNOWN"],
            includeStdlib: false
        )
        #expect(opts.lazyThreadSafetyMode == .synchronized)
    }

    @Test func testAdvancedTypeInferenceFlagsAreDetected() {
        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .kirDump,
            target: defaultTargetTriple(),
            frontendFlags: [
                "new-inference",
                "unrestricted-builder-inference",
                "ProperTypeInferenceConstraintsProcessing",
            ],
            includeStdlib: false
        )

        #expect(opts.useNewInference)
        #expect(opts.useUnrestrictedBuilderInference)
        #expect(opts.useProperTypeInferenceConstraintsProcessing)
    }

    // MARK: - nativeLinkLibraries

    /// KUU-4460: a `-l` name that resolves to a `.kklib` bundle under the
    /// kklib search paths must not be forwarded to `ld` — its objects already
    /// reach the linker through kklib discovery.
    @Test func testNativeLinkLibrariesFiltersKklibBundles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("libtiny.kklib"), withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("plain.kklib"), withIntermediateDirectories: true
        )

        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .executable,
            searchPaths: [directory.path],
            linkLibraries: ["tiny", "plain", "sqlite3"],
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        #expect(opts.nativeLinkLibraries == ["sqlite3"])
    }

    @Test func testNativeLinkLibrariesDirectKklibSearchPath() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bundle = directory.appendingPathComponent("tiny.kklib")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .executable,
            searchPaths: [bundle.path],
            linkLibraries: ["tiny"],
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        #expect(opts.nativeLinkLibraries.isEmpty)
    }

    @Test func testNativeLinkLibrariesPassesThroughUnresolvedNames() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("unrelated.kklib"), withIntermediateDirectories: true
        )

        let opts = CompilerOptions(
            moduleName: "Test",
            inputs: [],
            outputPath: "/out",
            emit: .executable,
            searchPaths: [directory.path],
            linkLibraries: ["runtime", "dir/nested"],
            target: defaultTargetTriple(),
            includeStdlib: false
        )
        #expect(opts.nativeLinkLibraries == ["runtime", "dir/nested"])
    }

    // MARK: - EmitMode

    @Test func testEmitModeRawValues() {
        #expect(EmitMode.executable.rawValue == "executable")
        #expect(EmitMode.object.rawValue == "object")
        #expect(EmitMode.llvmIR.rawValue == "llvmIR")
        #expect(EmitMode.kirDump.rawValue == "kirDump")
        #expect(EmitMode.library.rawValue == "library")
    }

    // MARK: - OptimizationLevel

    @Test func testOptimizationLevelRawValues() {
        #expect(OptimizationLevel.O0.rawValue == 0)
        #expect(OptimizationLevel.O1.rawValue == 1)
        #expect(OptimizationLevel.O2.rawValue == 2)
        #expect(OptimizationLevel.O3.rawValue == 3)
    }

    // MARK: - LazyDelegateThreadSafetyMode

    @Test func testLazyDelegateThreadSafetyModeRawValues() {
        #expect(LazyDelegateThreadSafetyMode.synchronized.rawValue == 1)
        #expect(LazyDelegateThreadSafetyMode.none.rawValue == 0)
        #expect(LazyDelegateThreadSafetyMode.publication.rawValue == 2)
    }

}

@Suite
struct CompilerTypesTests {

    @Test func testTargetTripleWithNilOsVersion() {
        let triple = TargetTriple(arch: "x86_64", vendor: "unknown", os: "linux", osVersion: nil)
        #expect(triple.arch == "x86_64")
        #expect(triple.vendor == "unknown")
        #expect(triple.os == "linux")
        #expect(triple.osVersion == nil)
    }

    @Test func testCompilerOptionsDebugInfoPropertyGetAndSet() {
        let target = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        var options = CompilerOptions(
            moduleName: "M",
            inputs: ["a.kt"],
            outputPath: "out",
            emit: .object,
            target: target,
            debugInfo: false,
            includeStdlib: false
        )
        #expect(!(options.debugInfo))
        options.debugInfo = true
        #expect(options.debugInfo)
    }

    @Test func testInitWithDebugInfo() {
        let target = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: nil)
        let options = CompilerOptions(
            moduleName: "ModuleWithDebug",
            inputs: ["b.kt"],
            outputPath: "out2",
            emit: .executable,
            searchPaths: ["/sp"],
            libraryPaths: ["/lp"],
            linkLibraries: ["z"],
            target: target,
            optLevel: .O2,
            debugInfo: true,
            frontendFlags: ["-Xf"],
            irFlags: ["-Xi"],
            runtimeFlags: ["-Xr"],
            includeStdlib: false
        )
        #expect(options.moduleName == "ModuleWithDebug")
        #expect(options.inputs == ["b.kt"])
        #expect(options.outputPath == "out2")
        #expect(options.emit == .executable)
        #expect(options.searchPaths == ["/sp"])
        #expect(options.libraryPaths == ["/lp"])
        #expect(options.linkLibraries == ["z"])
        #expect(options.target == target)
        #expect(options.optLevel == .O2)
        #expect(options.debugInfo)
        #expect(options.frontendFlags == ["-Xf"])
        #expect(options.irFlags == ["-Xi"])
        #expect(options.runtimeFlags == ["-Xr"])
    }

    @Test func testHostDefaultTargetTripleMatchesCompileArchitecture() {
        let host = TargetTriple.hostDefault()
        #if os(Linux) && arch(arm64)
            #expect(host.arch == "aarch64")
        #elseif arch(arm64)
            #expect(host.arch == "arm64")
        #elseif arch(x86_64)
            #expect(host.arch == "x86_64")
        #endif
        #if os(Linux)
            #expect(host.vendor == "unknown")
            #expect(host.os == "linux-gnu")
        #else
            #expect(host.vendor == "apple")
            #expect(host.os == "macosx")
        #endif
        #expect(host.osVersion == nil)
    }

    @Test(arguments: ["executable", "object", "llvmIR", "kirDump", "library"])
    func testDefaultStdlibArtifactPolicy(emitMode: String) throws {
        let emit = try #require(EmitMode(rawValue: emitMode))
        func applies(allow: Bool = true, include: Bool = true,
                     only: Bool = false, path: String? = nil) -> Bool {
            CompilerOptions.shouldUseDefaultStdlib(
                allowDefaultStdlibLibrary: allow,
                includeStdlib: include,
                stdlibOnly: only,
                stdlibLibraryPath: path,
                emit: emit
            )
        }
        #expect(applies())
        #expect(!applies(allow: false))
        #expect(!applies(include: false))
        #expect(!applies(only: true))
        #expect(!applies(path: "/tmp/explicit.kklib"))

        let sourceOptions = CompilerOptions(
            moduleName: "SourceFallback",
            inputs: ["main.kt"],
            outputPath: "out",
            emit: emit,
            target: .hostDefault(),
            allowDefaultStdlibLibrary: false
        )
        #expect(!sourceOptions.allowDefaultStdlibLibrary)
        #expect(sourceOptions.stdlibLibraryPath == nil)
        #expect(sourceOptions.includeStdlib)
    }
}
#endif
