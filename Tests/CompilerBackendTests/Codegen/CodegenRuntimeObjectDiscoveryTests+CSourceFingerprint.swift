@testable import CompilerBackend
import Foundation
import Testing

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

extension CodegenRuntimeObjectDiscoveryTests {
    @Test(arguments: [
        "RuntimeCAtomics/include/RuntimeCAtomics.h",
        "RuntimeCAtomics/include/RuntimeCStdio.h",
        "RuntimeCAtomics/RuntimeCAtomics.c",
        "CSQLite/shim.h",
        "CSQLite/module.modulemap",
    ])
    func testRuntimeSourceFingerprintTracksCSources(relativePath: String) throws {
        let fileManager = FileManager.default
        let packageRoot = try makeFakeRuntimePackageRoot()
        defer { try? fileManager.removeItem(at: packageRoot) }
        let scratchRoot = fileManager.temporaryDirectory
            .appendingPathComponent("runtimefp-csources-\(UUID().uuidString)", isDirectory: true)
        defer { try? fileManager.removeItem(at: scratchRoot) }

        let file = packageRoot.appendingPathComponent("Sources/" + relativePath)
        try fileManager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "int before(void);".write(to: file, atomically: true, encoding: .utf8)

        let first = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )

        try "int after_the_edit(void);".write(to: file, atomically: true, encoding: .utf8)
        let edited = try CodegenRuntimeSupport.runtimeSourceFingerprint(
            packageRoot: packageRoot, scratchRoot: scratchRoot
        )
        #expect(edited != first)
    }

    @Test
    func testRuntimeSourceListingPreservesHistoricalNestedPathAndSignatureBytes() throws {
        let fm = FileManager.default
        let root = try makeFakeRuntimePackageRoot()
        defer { try? fm.removeItem(at: root) }
        let scratch = fm.temporaryDirectory.appendingPathComponent("runtimefp-listing-\(UUID())")
        defer { try? fm.removeItem(at: scratch) }

        // Missing, empty, excluded and nested inputs remain distinct.
        try fm.removeItem(at: root.appendingPathComponent("Sources/CSQLite"))
        let included: [(String, String, Data)] = [
            ("Runtime", "a.swift", Data([0x61, 0x00, 0xFF])),
            ("Runtime", "nested/z.swift", Data("e\u{301}\r\n".utf8)),
            ("RuntimeCAtomics", "nested/a.h", Data("a".utf8)),
            ("RuntimeCAtomics", "z.c", Data("z".utf8)),
        ]
        let excluded = [
            ("Runtime", ".hidden.swift"), ("Runtime", ".hidden/visible.swift"),
            ("Runtime", "nested/x.SWIFT"), ("Runtime", "nested/x.h"),
            ("RuntimeABI", "a.c"), ("RuntimeCAtomics", "nested/x.swift"),
        ]
        func write(_ module: String, _ relative: String, _ bytes: Data) throws {
            let file = root.appendingPathComponent("Sources/\(module)/\(relative)")
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try bytes.write(to: file)
        }
        for (module, relative, data) in included.reversed() {
            try write(module, relative, data)
        }
        for (module, relative) in excluded {
            try write(module, relative, Data("excluded".utf8))
        }

        // Independent reconstruction of the historical byte streams, keeping
        // module ordering, missing module delimiter and stat record fields.
        // Foundation on macOS returns an empty enumerator even for a missing
        // directory; another platform may return nil. Preserve either legacy
        // outcome rather than equating filesystem absence with a nil result.
        let missingEnumeratorIsNil = fm.enumerator(
            at: root.appendingPathComponent("Sources/CSQLite"),
            includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ) == nil
        let payload = included.reduce(into: "") { result, row in
            result += "\(row.0)/\(row.1)\u{0}\(String(decoding: row.2, as: UTF8.self))\u{1}"
        } + (missingEnumeratorIsNil ? "CSQLite-sources-missing\u{1}" : "")
        var signature = ""
        for module in ["Runtime", "RuntimeABI", "RuntimeCAtomics", "CSQLite"] {
            signature += module
            if module == "CSQLite" {
                if missingEnumeratorIsNil { signature += "missing" }
                continue
            }
            for (_, relative, _) in included.filter({ $0.0 == module }) {
                let path = root.appendingPathComponent("Sources/\(module)/\(relative)").standardizedFileURL.path
                var info = stat()
                try #require(path.withCString { stat($0, &info) } == 0)
                #if canImport(Darwin)
                let nanos = Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
                #else
                let nanos = Int64(info.st_mtim.tv_sec) * 1_000_000_000 + Int64(info.st_mtim.tv_nsec)
                #endif
                signature += "\(relative)\u{0}\(info.st_size)\u{0}\(nanos)\u{0}\(info.st_ino)"
            }
        }
        let expectedPayload = payload.utf8.reduce(UInt64(0xCBF29CE484222325)) { ($0 ^ UInt64($1)) &* 0x100000001B3 }
        let expectedSignature = signature.utf8.reduce(UInt64(0xCBF29CE484222325)) { ($0 ^ UInt64($1)) &* 0x100000001B3 }
        let expectedFingerprint = String(expectedPayload, radix: 16)
        let expectedSignatureKey = String(format: "%016llx", expectedSignature)
        let actual = try CodegenRuntimeSupport.runtimeSourceFingerprint(packageRoot: root, scratchRoot: scratch)
        #expect(actual == expectedFingerprint)
        let persistedURL = scratch.appendingPathComponent("source-fingerprints.json")
        let persisted = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: persistedURL))
        #expect(persisted == [expectedSignatureKey: expectedFingerprint])
    }

    @Test
    func testDirectObjectListingPreservesSortedVisibleSuffixes() throws {
        try withScratchLayout { build, scratch in
            for name in ["z.swift.o", "a.swift.o", ".hidden.o", "ignored.o.tmp", "ignored.O"] {
                try writeObject(build.appendingPathComponent(name))
            }
            let nested = build.appendingPathComponent("Runtime-t.build/Objects-normal/arm64/nested.o")
            try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
            try writeObject(nested)
            let actual = CodegenRuntimeSupport.discoverRuntimeObjectPaths(
                inScratchBuildDirectory: build, scratchRootDirectory: scratch
            ).map { URL(fileURLWithPath: $0).lastPathComponent }
            #expect(actual == ["a.swift.o", "z.swift.o"])
        }
    }
}
