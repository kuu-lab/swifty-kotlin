// swift-tools-version: 6.2
import PackageDescription
import Foundation

// Allow CI to compile CompilerCore with -O in debug builds without changing the
// default debug configuration, based on A/B measurements that showed a ~40%
// total job time reduction for the CompilerCore test shards.
let optimizeCompilerCore = ProcessInfo.processInfo.environment["KSWIFTK_OPTIMIZE_COMPILER_CORE"] == "1"
let dynamicBuild = ProcessInfo.processInfo.environment["KSWIFTK_DYNAMIC_BUILD"] == "1"
let disableReflectionMetadata = ProcessInfo.processInfo.environment["KSWIFTK_DISABLE_REFLECTION_METADATA"] != "0"

let noReflectionSwiftSettings: [SwiftSetting] = disableReflectionMetadata
    ? [.unsafeFlags(["-Xfrontend", "-disable-reflection-metadata"])]
    : []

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
        name: "CompilerProcessSupportTests",
        dependencies: ["CompilerProcessSupport"]
    ),
    .testTarget(
        name: "CompilerCoreTests",
        dependencies: ["CompilerCore", "CompilerJVMABI", "CompilerTestSupport", "GoldenHarnessSupport", "TestStdlibCache"],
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
    let targets: [Target]
    let environment = ProcessInfo.processInfo.environment
    // Local focused selection must not enter TestStdlibCompilerIdentity's
    // KSWIFTK_ environment fingerprint. CI uses its unchanged existing key.
    let sourceKeys = ["KSWIFTK_CI_TEST_SOURCES_JSON", "SWIFT_TEST_FOCUSED_SOURCES_JSON"].filter { environment[$0] != nil }
    if sourceKeys.count > 1 {
        fatalError("PR CI and focused test sources cannot be combined")
    }
    if let sourceKey = sourceKeys.first, let raw = environment[sourceKey] {
        let selected: [String: [String]]
        do {
            selected = try JSONDecoder().decode([String: [String]].self, from: Data(raw.utf8))
        } catch {
            fatalError("Invalid \(sourceKey): \(error)")
        }
        let unknown = Set(selected.keys).subtracting(allTestTargets.map(\.name)).sorted()
        if !unknown.isEmpty {
            fatalError("Unknown \(sourceKey) targets: \(unknown.joined(separator: ", "))")
        }
        targets = allTestTargets.filter { target in
            guard let sources = selected[target.name], !sources.isEmpty else { return false }
            target.sources = sources
            return true
        }
    } else {
        targets = allTestTargets
    }

    if ProcessInfo.processInfo.environment["KSWIFTK_CI_REBUILD_TEST_INDEX_UNITS"] == "1" {
        // The native Linux discovery task needs test index units, which a
        // cached compile does not replay. Keep CAS replay for production
        // targets. Pass this to the frontend explicitly, not the driver.
        let setting: SwiftSetting = .unsafeFlags(
            ["-Xfrontend", "-cache-disable-replay"], .when(platforms: [.linux])
        )
        for target in targets {
            target.swiftSettings = (target.swiftSettings ?? []) + [setting]
        }
    }
    return targets
}()

let package = Package(
    name: "KSwiftK",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .library(
            name: "CompilerCore",
            type: dynamicBuild ? .dynamic : nil,
            targets: dynamicBuild ? ["CompilerCore", "CompilerBackend"] : ["CompilerCore"]
        ),
        .executable(
            name: "kswiftc",
            targets: ["KSwiftKCLI"]
        ),
        .executable(
            name: "kswift-lsp",
            targets: ["KSwiftLSPCLI"]
        ),
        .library(name: "KotlinRuntime", targets: ["Runtime"]),
    ],
    targets: [
        .target(
            name: "RuntimeABI"
        ),
        .target(
            name: "CSHA256",
            cSettings: [.unsafeFlags(["-O2"])]
        ),
        .target(
            name: "SHA256Support",
            dependencies: ["CSHA256"],
            swiftSettings: noReflectionSwiftSettings
        ),
        .target(
            name: "CompilerSyntaxModel",
            swiftSettings: compilerCoreSwiftSettings
        ),
        .target(
            name: "CompilerJVMABI",
            dependencies: ["CompilerSyntaxModel"],
            swiftSettings: compilerCoreSwiftSettings
        ),
        .target(
            name: "CompilerProcessSupport",
            swiftSettings: noReflectionSwiftSettings
        ),
        .target(
            name: "CompilerCore",
            dependencies: ["CompilerProcessSupport", "CompilerSyntaxModel", "CompilerJVMABI", "RuntimeABI", "SHA256Support"],
            resources: [
                .copy("Stdlib"),
                .copy("LeanParserResources"),
                .copy("Plugins/JvmPluginHost.java"),
            ],
            swiftSettings: compilerCoreSwiftSettings
        ),
        .target(
            name: "CompilerBackend",
            dependencies: ["CompilerCore", "RuntimeABI"],
            swiftSettings: noReflectionSwiftSettings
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
                "GoldenHarnessExecutionSupport.swift",
                "GoldenHarnessExprFormat.swift",
                "GoldenHarnessSemaFormat.swift",
                "GoldenHarnessStableRenderContext.swift",
                "GoldenHarnessSymbolOrigin.swift",
                "GoldenHarnessTargetSection.swift",
            ]
        ),
        .executableTarget(
            name: "KSwiftKCLI",
            dependencies: ["CompilerCore", "CompilerBackend"],
            swiftSettings: noReflectionSwiftSettings
        ),
        .target(
            name: "LSPServer",
            dependencies: ["CompilerCore"],
            swiftSettings: noReflectionSwiftSettings
        ),
        .executableTarget(
            name: "KSwiftLSPCLI",
            dependencies: ["LSPServer", "CompilerCore", "CompilerBackend"],
            swiftSettings: noReflectionSwiftSettings
        ),
        .target(name: "RuntimeCAtomics"),
        .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
        .target(name: "Runtime", dependencies: ["RuntimeABI", "RuntimeCAtomics", "CSQLite"]),
    ] + activeTestTargets,
    swiftLanguageModes: [.v6]
)
