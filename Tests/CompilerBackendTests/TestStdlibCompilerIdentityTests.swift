#if canImport(Darwin)
@testable import CompilerBackend
@testable import TestStdlibCache
import Foundation
import Testing

@Suite
struct TestStdlibCompilerIdentityTests {
    @Test
    func testRequestIdsDoNotInvalidateCompilerEnvironment() {
        let original = ["CODEX_TOOL_CALL_ID": "first", "SDKROOT": "/sdk"]
        let next = ["CODEX_TOOL_CALL_ID": "second", "SDKROOT": "/sdk"]
        let changed = ["CODEX_TOOL_CALL_ID": "second", "SDKROOT": "/other"]
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(original) == TestStdlibCompilerIdentity.environmentFingerprint(next))
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(original) != TestStdlibCompilerIdentity.environmentFingerprint(changed))
    }

    @Test
    func fallbackFingerprintIncludesCompilerContext() throws {
        let image = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: image) }
        try Data("test-image".utf8).write(to: image)
        let first = try #require(TestStdlibCache.fullImageFingerprint(imageURL: image, context: "llvm-a"))
        let second = try #require(TestStdlibCache.fullImageFingerprint(imageURL: image, context: "llvm-b"))
        #expect(first != second)
        #expect(TestStdlibCache.fullImageFingerprint(imageURL: image, context: nil) == nil)
    }

    @Test
    func linuxExecutableMappingsRejectDeletedOrUnidentifiableCode() {
        let maps = """
        1000-2000 r--p 00000000 00:00 1 /tmp/data
        2000-3000 r-xp 00001000 00:00 1 /tmp/lib with spaces.so
        3000-4000 r-xp 00000000 00:00 0 [vdso]
        """
        #expect(TestStdlibCompilerIdentity.linuxExecutableMappings(maps) == ["/tmp/lib with spaces.so"])
        #expect(TestStdlibCompilerIdentity.linuxExecutableMappings(maps + "\n4000-5000 r-xp 0 00:00 2 /tmp/old.so (deleted)") == nil)
        #expect(TestStdlibCompilerIdentity.linuxExecutableMappings(maps + "\n4000-5000 r-xp 0 00:00 0") == nil)
    }

    @Test
    func linuxExecutableMappingsStripKernelColumnPadding() {
        let maps = """
        55d0c0a00000-55d0c0b00000 r-xp 00001000 08:01 1234                       /home/runner/KSwiftKPackageTests.xctest
        7f0000000000-7f0000001000 r-xp 00000000 08:01 5678                       /usr/lib/lib with spaces.so
        7ffd00000000-7ffd00002000 r-xp 00000000 00:00 0                          [vdso]
        """
        #expect(TestStdlibCompilerIdentity.linuxExecutableMappings(maps) == [
            "/home/runner/KSwiftKPackageTests.xctest",
            "/usr/lib/lib with spaces.so",
        ])
    }
}
#endif
