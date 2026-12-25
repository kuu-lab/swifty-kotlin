#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite("Driver.AndroidSDKLocator")
struct AndroidSDKLocatorTests {
    func makeSDK(
        _ body: (URL) throws -> Void
    ) throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("android-sdk-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(root)
    }

    private func makeBuildTools(_ root: URL, _ version: String, withD8: Bool = true) throws {
        let dir = root.appendingPathComponent("build-tools/\(version)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if withD8 {
            let d8 = dir.appendingPathComponent("d8")
            try Data("#!/bin/sh\n".utf8).write(to: d8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d8.path)
        }
    }

    func makePlatform(_ root: URL, _ api: String) throws {
        let dir = root.appendingPathComponent("platforms/android-\(api)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("jar".utf8).write(to: dir.appendingPathComponent("android.jar"))
    }

    @Test
    func locatesNewestBuildToolsAndPlatform() throws {
        try makeSDK { root in
            try makeBuildTools(root, "34.0.0")
            try makeBuildTools(root, "36.0.0")
            try makeBuildTools(root, "37.0.0", withD8: false)
            try makeBuildTools(root, "38.0.0")
            let nonExecutableD8 = root.appendingPathComponent("build-tools/38.0.0/d8")
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: nonExecutableD8.path
            )
            try makePlatform(root, "34")
            try makePlatform(root, "36")

            let toolchain = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                environment: [:]
            )
            #expect(toolchain.buildToolsDirectory.lastPathComponent == "36.0.0")
            #expect(toolchain.d8Path.hasSuffix("build-tools/36.0.0/d8"))
            #expect(toolchain.androidJarPath?.hasSuffix("platforms/android-36/android.jar") == true)
        }
    }

    @Test
    func honorsExplicitVersions() throws {
        try makeSDK { root in
            try makeBuildTools(root, "34.0.0")
            try makeBuildTools(root, "36.0.0")
            try makeBuildTools(root, "9.0.0")
            try makeBuildTools(root, "37.0.0", withD8: false)
            try Data().write(to: root.appendingPathComponent("build-tools/99.0.0"))
            try makePlatform(root, "34")
            try makePlatform(root, "36")

            let toolchain = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: "34.0.0", compileSdk: "34",
                environment: [:]
            )
            #expect(toolchain.buildToolsDirectory.lastPathComponent == "34.0.0")
            #expect(toolchain.androidJarPath?.hasSuffix("platforms/android-34/android.jar") == true)

            let missingVersion = #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: "99.0.0", compileSdk: nil,
                    environment: [:]
                )
            }
            #expect(missingVersion?.description ==
                AndroidSDKError.buildToolsNotFound(
                    "Requested version '99.0.0' is not installed (have: 37.0.0, 36.0.0, 34.0.0, 9.0.0)."
                ).description)

            let explicitWithoutD8 = #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: "37.0.0", compileSdk: nil,
                    environment: [:]
                )
            }
            #expect(explicitWithoutD8?.description == AndroidSDKError.toolMissing("d8").description)
            #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: nil, compileSdk: "99",
                    environment: [:]
                )
            }
        }
    }

    @Test
    func versionComparisonHandlesNormalizationNumericOrderAndTieBreaks() throws {
        try makeSDK { root in
            try makeBuildTools(root, "35.0.0")
            try makePlatform(root, "35.0")

            let forward = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: nil, compileSdk: "35",
                environment: [:]
            )
            #expect(forward.androidJarPath?.hasSuffix("platforms/android-35.0/android.jar") == true)
        }
        try makeSDK { root in
            try makeBuildTools(root, "35.0.0")
            try makePlatform(root, "35")

            let reverse = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: nil, compileSdk: "35.0",
                environment: [:]
            )
            #expect(reverse.androidJarPath?.hasSuffix("platforms/android-35/android.jar") == true)
        }
        try makeSDK { root in
            try makeBuildTools(root, "9.0.0")
            try makeBuildTools(root, "10.0.0")
            try makePlatform(root, "36")

            let toolchain = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                environment: [:]
            )
            #expect(toolchain.buildToolsDirectory.lastPathComponent == "10.0.0")
        }
        try makeSDK { root in
            try makeBuildTools(root, "35.x.0")
            try makeBuildTools(root, "35.0.0")
            try makePlatform(root, "36")

            let toolchain = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                environment: [:]
            )
            #expect(toolchain.buildToolsDirectory.lastPathComponent == "35.0.0")
        }
        try makeSDK { root in
            try makeBuildTools(root, "35.0.0")
            try makeBuildTools(root, "35.00.0")
            try makePlatform(root, "36")

            let toolchain = try AndroidSDKLocator.locate(
                sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                environment: [:]
            )
            #expect(toolchain.buildToolsDirectory.lastPathComponent == "35.00.0")
        }
    }

    @Test
    func reportsMissingD8AfterFallingBackToTheNewestDirectory() throws {
        try makeSDK { root in
            try makeBuildTools(root, "9.0.0", withD8: false)
            try makeBuildTools(root, "10.0.0", withD8: false)
            try makePlatform(root, "36")

            let missingD8 = #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                    environment: [:]
                )
            }
            #expect(missingD8?.description == AndroidSDKError.toolMissing("d8").description)

            let missingPlatform = #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: nil, compileSdk: "99",
                    environment: [:]
                )
            }
            #expect(missingPlatform?.description ==
                AndroidSDKError.platformNotFound(
                    "Requested compile SDK '99' is not installed (have: 36)."
                ).description)
        }
    }

    @Test
    func distinguishesEmptyBuildToolsFromAMissingExplicitVersion() throws {
        try makeSDK { root in
            let buildTools = root.appendingPathComponent("build-tools", isDirectory: true)
            try FileManager.default.createDirectory(at: buildTools, withIntermediateDirectories: true)

            let empty = #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                    environment: [:]
                )
            }
            #expect(empty?.description == AndroidSDKError.buildToolsNotFound("\(buildTools.path) is empty.").description)

            let missingVersion = #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: "99.0.0", compileSdk: nil,
                    environment: [:]
                )
            }
            #expect(missingVersion?.description ==
                AndroidSDKError.buildToolsNotFound("Requested version '99.0.0' is not installed (have: ).").description)
        }
    }

    @Test
    func resolvesSDKRootFromEnvironment() throws {
        try makeSDK { root in
            try makeBuildTools(root, "36.0.0")
            try makePlatform(root, "36")
            let jar = try AndroidSDKLocator.androidJarPath(
                sdkPath: nil, compileSdk: nil,
                environment: ["ANDROID_HOME": root.path],
                homeDirectory: FileManager.default.temporaryDirectory
            )
            #expect(jar.hasSuffix("platforms/android-36/android.jar"))
        }
    }

    @Test
    func reportsMissingSDKAndTools() throws {
        let empty = FileManager.default.temporaryDirectory
            .appendingPathComponent("android-sdk-empty-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: empty) }

        #expect(throws: AndroidSDKError.self) {
            try AndroidSDKLocator.locate(
                sdkPath: empty.path, buildToolsVersion: nil, compileSdk: nil,
                environment: [:], homeDirectory: empty
            )
        }
        try makeSDK { root in
            // platforms only, no build-tools
            try makePlatform(root, "36")
            #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.locate(
                    sdkPath: root.path, buildToolsVersion: nil, compileSdk: nil,
                    environment: [:]
                )
            }
            // build-tools only, no platform: androidJarPath fails
            try? FileManager.default.removeItem(at: root.appendingPathComponent("platforms"))
            try makeBuildTools(root, "36.0.0")
            #expect(throws: AndroidSDKError.self) {
                try AndroidSDKLocator.androidJarPath(
                    sdkPath: root.path, compileSdk: nil, environment: [:]
                )
            }
        }
    }
}

extension AndroidSDKLocatorTests {
    @Test
    func explicitCompileSDKSelectsFirstMatchingJarInDirectoryOrder() throws {
        try makeSDK { root in
            try makePlatform(root, "35")
            try makePlatform(root, "35.0")
            try makePlatform(root, "36")

            let platforms = root.appendingPathComponent("platforms", isDirectory: true)
            let entries = try FileManager.default.contentsOfDirectory(at: platforms, includingPropertiesForKeys: nil)
            let firstMatch = try #require(entries.first {
                ["android-35", "android-35.0"].contains($0.lastPathComponent)
            })

            for requested in ["35", "35.0"] {
                let jar = try AndroidSDKLocator.androidJarPath(
                    sdkPath: root.path, compileSdk: requested, environment: [:], homeDirectory: root
                )
                #expect(jar.hasSuffix("/platforms/\(firstMatch.lastPathComponent)/android.jar"))
            }
        }
    }

    @Test
    func platformSelectionOrdersOnlyInstalledJars() throws {
        try makeSDK { root in
            for version in ["9", "10.0", "10.x", "10.00", "10", ""] {
                try makePlatform(root, version)
            }
            let platforms = root.appendingPathComponent("platforms", isDirectory: true)
            let missingJar = platforms.appendingPathComponent("android-100", isDirectory: true)
            let unrelated = platforms.appendingPathComponent("preview-999", isDirectory: true)
            for directory in [missingJar, unrelated] {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            try Data("jar".utf8).write(to: unrelated.appendingPathComponent("android.jar"))

            let jar = try AndroidSDKLocator.androidJarPath(
                sdkPath: root.path, compileSdk: nil, environment: [:], homeDirectory: root
            )
            #expect(jar.hasSuffix("/platforms/android-10.00/android.jar"))
            try expectMissingPlatform(
                root, requested: "100",
                detail: "Requested compile SDK '100' is not installed (have: 10.00, 10.0, 10.x, 10, 9)."
            )
        }
    }

    @Test
    func emptyAndMissingPlatformDirectoriesKeepTheirDiagnostics() throws {
        try makeSDK { root in
            let platforms = root.appendingPathComponent("platforms", isDirectory: true)
            try FileManager.default.createDirectory(at: platforms, withIntermediateDirectories: true)
            try expectMissingPlatform(
                root, requested: "", detail: "Requested compile SDK '' is not installed."
            )
            try expectMissingPlatform(
                root, requested: nil, detail: "No platforms/android-*/android.jar under \(root.standardizedFileURL.path)."
            )

            try FileManager.default.removeItem(at: platforms)
            let buildTools = root.appendingPathComponent("build-tools", isDirectory: true)
            try FileManager.default.createDirectory(at: buildTools, withIntermediateDirectories: true)
            try expectMissingPlatform(
                root, requested: "36", detail: "No platforms/android-*/android.jar under \(root.standardizedFileURL.path)."
            )
        }
    }

    private func expectMissingPlatform(_ root: URL, requested: String?, detail: String) throws {
        do {
            _ = try AndroidSDKLocator.androidJarPath(
                sdkPath: root.path, compileSdk: requested, environment: [:], homeDirectory: root
            )
            Issue.record("Expected a missing Android SDK platform")
        } catch AndroidSDKError.platformNotFound(let actual) {
            #expect(actual == detail)
        }
    }
}
#endif
