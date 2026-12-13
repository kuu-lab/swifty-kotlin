#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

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
