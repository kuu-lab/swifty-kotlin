#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct FileFingerprintTests {

    // MARK: - Compute from file contents

    @Test
    func testComputeFromContentsProducesConsistentHash() {
        let data = Data("fun main() {}".utf8)
        let fp1 = FileFingerprint.compute(for: "/fake/path.kt", contents: data)
        let fp2 = FileFingerprint.compute(for: "/fake/path.kt", contents: data)
        #expect(fp1.contentHash == fp2.contentHash)
        #expect(fp1.path == "/fake/path.kt")
    }

    @Test
    func testComputeFromContentsDifferentContentsDifferentHash() {
        let data1 = Data("fun main() {}".utf8)
        let data2 = Data("fun main() { println() }".utf8)
        let fp1 = FileFingerprint.compute(for: "/a.kt", contents: data1)
        let fp2 = FileFingerprint.compute(for: "/a.kt", contents: data2)
        #expect(fp1.contentHash != fp2.contentHash)
    }

    @Test
    func testComputeFromContentsEmptyData() {
        let data = Data()
        let fp = FileFingerprint.compute(for: "/empty.kt", contents: data)
        // SHA-256 of empty input is a well-known constant
        #expect(fp.contentHash == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    // MARK: - Compute from file path

    @Test
    func testComputeFromPathReturnsNilForNonExistentFile() {
        let fp = FileFingerprint.compute(for: "/nonexistent/path/that/does/not/exist.kt")
        #expect(fp == nil)
    }

    @Test
    func testComputeFromPathReturnsValidFingerprintForExistingFile() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt")
        try "hello world".write(to: tempURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let fp = FileFingerprint.compute(for: tempURL.path)
        #expect(fp != nil)
        #expect(fp?.path == tempURL.path)
        #expect(fp?.contentHash.isEmpty == false)
        #expect(try #require(fp?.mtimeNanos) > 0)
    }

    // MARK: - contentChanged

    @Test
    func testContentChangedReturnsTrueForDifferentHashes() {
        let fp1 = FileFingerprint(path: "/a.kt", contentHash: "aaa", mtimeNanos: 100)
        let fp2 = FileFingerprint(path: "/a.kt", contentHash: "bbb", mtimeNanos: 100)
        #expect(fp1.contentChanged(from: fp2))
    }

    @Test
    func testContentChangedReturnsFalseForSameHash() {
        let fp1 = FileFingerprint(path: "/a.kt", contentHash: "same", mtimeNanos: 100)
        let fp2 = FileFingerprint(path: "/a.kt", contentHash: "same", mtimeNanos: 200)
        #expect(!(fp1.contentChanged(from: fp2)))
    }

    // MARK: - Codable round-trip

    @Test
    func testCodableRoundTrip() throws {
        let fp = FileFingerprint(path: "/test.kt", contentHash: "deadbeef", mtimeNanos: 42)
        let encoder = JSONEncoder()
        let data = try encoder.encode(fp)
        let decoder = JSONDecoder()
        let restored = try decoder.decode(FileFingerprint.self, from: data)
        #expect(fp == restored)
    }

    // MARK: - SHA-256 correctness

    @Test
    func testSHA256KnownVector() {
        // "abc" -> ba7816bf 8f01cfea 414140de 5dae2223 b00361a3 96177a9c b410ff61 f20015ad
        let data = Data("abc".utf8)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test
    func testSHA256MultiBlockVector() {
        // 56-byte NIST vector: padding spills into a second block, exercising
        // the tail path of the in-place buffer hasher.
        let data = Data("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
    }

    @Test
    func testSHA256MillionAVector() {
        // 1_000_000 'a' — many full blocks plus a non-empty tail block.
        let data = Data(repeating: UInt8(ascii: "a"), count: 1_000_000)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    @Test
    func testSHA256BlockAlignedInput() {
        // Exactly 64 bytes — no tail bytes at all; the padding block is all
        // zeros after the 0x80 marker.
        let data = Data(repeating: UInt8(ascii: "b"), count: 64)
        let fp = FileFingerprint.compute(for: "/test.kt", contents: data)
        #expect(fp.contentHash == "a0fab1377f49a759b57f63318262ebe89fabfc990e8e93ceac2984561482b9d4")
    }
}

@Suite
struct IncrementalEnvironmentFingerprintTests {

    private let tempDir = FileManager.default.temporaryDirectory.path
        + "/kswiftk-envfp-\(UUID().uuidString)"

    private func makeOptions(
        searchPaths: [String] = [],
        libraryPaths: [String] = [],
        linkLibraries: [String] = []
    ) -> CompilerOptions {
        CompilerOptions(
            moduleName: "T", inputs: [tempDir + "/main.kt"],
            outputPath: tempDir + "/out", emit: .kirDump,
            searchPaths: searchPaths, libraryPaths: libraryPaths,
            linkLibraries: linkLibraries,
            target: defaultTargetTriple(),
            includeStdlib: false
        )
    }

    // MARK: - file signature

    @Test
    func testSignatureNilForMissingFile() {
        #expect(IncrementalEnvironmentFingerprint.signature(of: tempDir + "/missing") == nil)
    }

    @Test
    func testSignatureChangesWithFileContents() throws {
        let path = tempDir + "/libthing.a"
        try FileManager.default.createDirectory(atPath: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        try Data("v1".utf8).write(to: URL(fileURLWithPath: path))
        let first = try #require(IncrementalEnvironmentFingerprint.signature(of: path))
        // Size is part of the signature, so a rewrite changes it.
        try Data("v1-v1".utf8).write(to: URL(fileURLWithPath: path))
        let second = try #require(IncrementalEnvironmentFingerprint.signature(of: path))
        #expect(first != second)
    }

    // MARK: - environment sensitivity

    @Test
    func testFingerprintDeterministicForSameInputs() {
        let options = makeOptions()
        let environment = ["PATH": "/usr/bin:/bin", "HOME": "/home/test"]
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        #expect(first == second)
    }

    @Test
    func testEnvironmentVariableChangeAltersFingerprint() {
        let options = makeOptions()
        let base = ["PATH": "/usr/bin:/bin"]
        let changed = ["PATH": "/usr/bin:/bin", "KSWIFTK_EXTRA": "1"]
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: base
        )
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: changed
        )
        #expect(first != second)
        #expect(second.contains { $0 == "env:KSWIFTK_EXTRA=1" })
    }

    // MARK: - link library inputs

    @Test
    func testLinkLibraryResolutionAltersFingerprint() throws {
        let libDir = tempDir + "/libs"
        try FileManager.default.createDirectory(atPath: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        try Data("lib".utf8).write(to: URL(fileURLWithPath: libDir + "/libfoo.a"))

        let environment = ["PATH": "/usr/bin:/bin"]
        let withoutLib = IncrementalEnvironmentFingerprint.fingerprint(
            for: makeOptions(libraryPaths: [libDir], linkLibraries: ["foo"]),
            environment: environment
        )
        #expect(withoutLib.contains { $0.hasPrefix("lib:foo=") })

        // Replacing the library bytes changes the signature part.
        try Data("lib-lib".utf8).write(to: URL(fileURLWithPath: libDir + "/libfoo.a"))
        let relinked = IncrementalEnvironmentFingerprint.fingerprint(
            for: makeOptions(libraryPaths: [libDir], linkLibraries: ["foo"]),
            environment: environment
        )
        #expect(withoutLib != relinked)
    }

    // MARK: - .kklib inputs

    @Test
    func testKklibManifestAndObjectsAlterFingerprint() throws {
        let searchDir = tempDir + "/search"
        let kklib = searchDir + "/Dep.kklib"
        try FileManager.default.createDirectory(atPath: kklib, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tempDir) }
        try Data("obj".utf8).write(to: URL(fileURLWithPath: kklib + "/dep.o"))
        try #"{"objects":["dep.o"]}"#.write(
            toFile: kklib + "/manifest.json", atomically: true, encoding: .utf8
        )

        let environment = ["PATH": "/usr/bin:/bin"]
        let options = makeOptions(searchPaths: [searchDir])
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        #expect(first.contains { $0.hasPrefix("kklib=") && $0.contains("Dep.kklib") })

        // A manifest rewrite invalidates the fingerprint even when object
        // bytes are untouched.
        try #"{"objects":["dep.o"],"other":1}"#.write(
            toFile: kklib + "/manifest.json", atomically: true, encoding: .utf8
        )
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: environment
        )
        #expect(first != second)
    }

    @Test
    func testUnrelatedOptionsKeepStaticParts() {
        // The environment/toolchain portion must not depend on source inputs,
        // so two compiles in one process share the same static parts.
        let environment = ["PATH": "/usr/bin:/bin"]
        let first = IncrementalEnvironmentFingerprint.fingerprint(
            for: makeOptions(), environment: environment
        )
        var other = makeOptions()
        other.inputs = [tempDir + "/other.kt"]
        let second = IncrementalEnvironmentFingerprint.fingerprint(
            for: other, environment: environment
        )
        #expect(first == second)
        #expect(first.contains { $0.hasPrefix("executable=") })
    }
}
#endif
