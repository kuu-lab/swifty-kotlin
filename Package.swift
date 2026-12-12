// swift-tools-version: 6.2
import PackageDescription
import Foundation

// Allow CI to compile CompilerCore with -O in debug builds without changing the
// default debug configuration, based on A/B measurements that showed a ~40%
// total job time reduction for the CompilerCore test shards.
let optimizeCompilerCore = ProcessInfo.processInfo.environment["KSWIFTK_OPTIMIZE_COMPILER_CORE"] == "1"

let ciSelectedTestTargets: Set<String>? = {
    guard let raw = ProcessInfo.processInfo.environment["KSWIFTK_CI_TEST_TARGETS"], !raw.isEmpty else {
        return nil
    }
    if raw == "none" {
        return []
    }
    return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
}()

// `-enable-testing` is required for `@testable import CompilerCore` from
// GoldenHarnessSupport in release builds. Optionally add `-O` in debug when CI
// requests it to keep test-shard build times low.
let compilerCoreSwiftSettings: [SwiftSetting] = {
    var settings: [SwiftSetting] = [.unsafeFlags(["-enable-testing"])]
    if optimizeCompilerCore {
        settings.append(.unsafeFlags(["-O"], .when(configuration: .debug)))
    }
    return settings
}()

let allTestTargets: [Target] = [
    .testTarget(
        name: "CompilerCoreTests",
        dependencies: ["CompilerCore", "CompilerTestSupport", "GoldenHarnessSupport", "GoldenHarnessWorker", "TestStdlibCache"],
        path: "Tests/CompilerCoreTests",
        exclude: [
            "GoldenCases",
            "Klib/Fixtures",
            "Fixtures/KUU-2210",
            "Fixtures/KUU-2415",
        ]
    ),
    .testTarget(
        name: "CompilerCoreFrontendTests",
        dependencies: ["CompilerCore", "CompilerTestSupport", "RuntimeABI"],
        path: "Tests/CompilerCoreFrontendTests"
    ),
    .testTarget(
        name: "CompilerCoreSemaTests",
        dependencies: ["CompilerCore", "CompilerTestSupport", "TestStdlibCache", "RuntimeABI"],
        path: "Tests/CompilerCoreSemaTests",
        exclude: [
            "Fixtures",
        ]
    ),
    .testTarget(
        name: "CompilerCoreKIRLoweringTests",
        dependencies: ["CompilerCore", "CompilerTestSupport", "TestStdlibCache", "RuntimeABI"],
        path: "Tests/CompilerCoreKIRLoweringTests"
    ),
    .testTarget(
        name: "CompilerBackendTests",
        dependencies: ["CompilerBackend", "CompilerCore", "CompilerTestSupport", "TestStdlibCache"],
        path: "Tests/CompilerBackendTests",
        exclude: [
            "Fixtures",
        ]
    ),
    .testTarget(
        name: "RuntimeTests",
        dependencies: ["Runtime", "RuntimeABI"],
        path: "Tests/RuntimeTests"
    ),
    .testTarget(
        name: "RuntimeTestsParallel",
        dependencies: ["Runtime", "RuntimeABI"],
        path: "Tests/RuntimeTestsParallel"
    ),
    .testTarget(
        name: "KSwiftKCLITests",
        dependencies: ["KSwiftKCLI", "CompilerCore", "CompilerBackend"],
        path: "Tests/KSwiftKCLITests"
    ),
    .testTarget(
        name: "LSPServerTests",
        dependencies: ["LSPServer", "CompilerCore"],
        path: "Tests/LSPServerTests"
    ),
]

let activeTestTargets: [Target] = {
    guard let selected = ciSelectedTestTargets else { return allTestTargets }
    let known = Set(allTestTargets.map(\.name))
    let unknown = selected.subtracting(known).sorted()
    if !unknown.isEmpty {
        fatalError("Unknown KSWIFTK_CI_TEST_TARGETS entries: \(unknown.joined(separator: ", "))")
    }
    return allTestTargets.filter { selected.contains($0.name) }
}()

let package = Package(
    name: "KSwiftK",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "CompilerCore",
            targets: ["CompilerCore"]
        ),
        .library(
            name: "KotlinRuntime",
            targets: ["Runtime"]
        ),
        .executable(
            name: "kswiftc",
            targets: ["KSwiftKCLI"]
        ),
        .executable(
            name: "kswift-lsp",
            targets: ["KSwiftLSPCLI"]
        )
    ],
    targets: [
        .plugin(name: "VerifyLeanParser", capability: .buildTool()),
        // Register the Lean tree in SwiftPM's package structure so renames invalidate cached plugin inputs.
        .target(
            name: "LeanParserSourceInputs",
            path: "Sources/LeanParser",
            exclude: ["Bridge.c", "Bridge", "BridgeSupport.h", "lakefile.toml", "lake-manifest.json", "lean-toolchain"],
            resources: [.copy("ParserProofs")]
        ),
        .target(
            name: "RuntimeABI"
        ),
        .target(
            name: "RuntimeCAtomics"
        ),
        .target(
            name: "CSHA256",
            cSettings: [.unsafeFlags(["-O2"])]
        ),
        .target(
            name: "SHA256Support",
            dependencies: ["CSHA256"]
        ),
        .systemLibrary(
            name: "CSQLite",
            providers: [
                .apt(["libsqlite3-dev"]),
            ]
        ),
        .target(
            name: "CompilerCore",
            dependencies: ["RuntimeABI", "SHA256Support"],
            resources: [
                .copy("Stdlib"),
                .copy("LeanParserResources"),
                .copy("Plugins/JvmPluginHost.java"),
            ],
            swiftSettings: compilerCoreSwiftSettings,
            plugins: [.plugin(name: "VerifyLeanParser")]
        ),
        .target(
            name: "CompilerBackend",
            dependencies: ["CompilerCore", "RuntimeABI"]
        ),
        .target(
            name: "TestStdlibCache",
            dependencies: ["CompilerCore", "CompilerBackend"]
        ),
        .target(
            name: "CompilerTestSupport",
            dependencies: ["CompilerCore", "RuntimeABI"],
            path: "Sources/CompilerTestSupport"
        ),
        .target(
            name: "GoldenHarnessSupport",
            dependencies: ["CompilerCore"],
            path: "Sources/GoldenHarnessSupport",
            sources: [
                "GoldenHarnessAPI.swift",
                "GoldenHarnessCaseDiscovery.swift",
                "GoldenHarnessCaseSpec.swift",
                "GoldenHarnessDump.swift",
                "GoldenHarnessExprFormat.swift",
                "GoldenHarnessGoldenFileIO.swift",
                "GoldenHarnessPipeline.swift",
                "GoldenHarnessGoldenSuiteKind.swift",
                "GoldenHarnessPaths.swift",
                "GoldenHarnessSemaFormat.swift",
                "GoldenHarnessStableRenderContext.swift",
                "GoldenHarnessSymbolOrigin.swift",
                "GoldenHarnessSyntaxFormat.swift",
                "GoldenHarnessTargetSection.swift",
            ]
        ),
        .executableTarget(
            name: "KSwiftKCLI",
            dependencies: ["CompilerCore", "CompilerBackend"]
        ),
        .target(
            name: "LSPServer",
            dependencies: ["CompilerCore"]
        ),
        .executableTarget(
            name: "KSwiftLSPCLI",
            dependencies: ["LSPServer", "CompilerCore", "CompilerBackend"]
        ),
        .executableTarget(
            name: "GoldenHarnessWorker",
            dependencies: ["GoldenHarnessSupport"],
            path: "Sources/GoldenHarnessWorker"
        ),
        .target(
            name: "Runtime",
            dependencies: ["RuntimeABI", "RuntimeCAtomics", "CSQLite"]
        ),
    ] + activeTestTargets,
    swiftLanguageModes: [.v6]
)
