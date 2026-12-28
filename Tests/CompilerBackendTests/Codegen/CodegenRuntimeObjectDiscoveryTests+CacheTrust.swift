@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension CodegenRuntimeObjectDiscoveryTests {
    @Test
    func testRuntimeProductAndManifestPathsUseExplicitBuildRoot() throws {
        try withScratchLayout { _, scratchRoot in
            let root = scratchRoot.appendingPathComponent("real cache", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let alias = scratchRoot.appendingPathComponent("alias cache", isDirectory: true)
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: root)
            let canonicalRoot = alias.resolvingSymlinksInPath()
            #expect(canonicalRoot.path == root.resolvingSymlinksInPath().path)
            let target = TargetTriple(arch: "arm64", vendor: "apple", os: "macosx", osVersion: "14.0")
            for buildRoot in [alias, canonicalRoot] {
                for configuration in [RuntimeBuildConfiguration.debug, .release] {
                    let products = CodegenRuntimeSupport.runtimeProductsDirectory(
                        in: buildRoot, target: target, configuration: configuration
                    )
                    #expect(products.path == buildRoot.path + "/arm64-apple-macosx14.0/\(configuration.rawValue)/Runtime.build")
                    let manifest = CodegenRuntimeSupport.runtimeObjectsManifestURL(
                        in: buildRoot, configuration: configuration
                    )
                    #expect(manifest.path == buildRoot.path + "/objects-\(configuration.rawValue).manifest")
                    #expect(!FileManager.default.fileExists(atPath: products.path))
                    #expect(!FileManager.default.fileExists(atPath: manifest.path))
                }
            }
            #expect(alias.path != canonicalRoot.path)
        }
    }

    @Test
    func manifestRejectsChangedObjectsAndUntrustedDirectories() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let object = buildDirectory.appendingPathComponent("Runtime.o")
            let manifest = scratchRoot.appendingPathComponent("objects-debug.manifest")
            try writeObject(object)
            try CodegenRuntimeSupport.writeRuntimeObjectsManifest([object.path], to: manifest)
            #expect(CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(manifestURL: manifest).count == 1)

            try Data("changed".utf8).write(to: object)
            #expect(CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(manifestURL: manifest).isEmpty)
            try writeObject(object)
            try FileManager.default.setAttributes([.posixPermissions: 0o775], ofItemAtPath: buildDirectory.path)
            #expect(CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(manifestURL: manifest).isEmpty)
        }
    }

    @Test
    func manifestWriterRejectsObjectsOutsideItsCache() throws {
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".o")
        defer { try? FileManager.default.removeItem(at: outside) }
        try writeObject(outside)
        try withScratchLayout { _, scratchRoot in
            let manifest = scratchRoot.appendingPathComponent("objects-debug.manifest")
            #expect(throws: CodegenRuntimeSupportError.self) {
                try CodegenRuntimeSupport.writeRuntimeObjectsManifest([outside.path], to: manifest)
            }
        }
    }

    @Test
    func manifestReaderRejectsLegacyPathsAndSymlinks() throws {
        try withScratchLayout { buildDirectory, scratchRoot in
            let object = buildDirectory.appendingPathComponent("Runtime.o")
            let other = buildDirectory.appendingPathComponent("Other.o")
            let manifest = scratchRoot.appendingPathComponent("objects-debug.manifest")
            try writeObject(object)
            try writeObject(other)
            try Data((object.path + "\n").utf8).write(to: manifest)
            #expect(CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(manifestURL: manifest).isEmpty)

            try CodegenRuntimeSupport.writeRuntimeObjectsManifest([object.path], to: manifest)
            try FileManager.default.removeItem(at: object)
            try FileManager.default.createSymbolicLink(at: object, withDestinationURL: other)
            #expect(CodegenRuntimeSupport.manifestValidatedRuntimeObjectPaths(manifestURL: manifest).isEmpty)
        }
    }
}
