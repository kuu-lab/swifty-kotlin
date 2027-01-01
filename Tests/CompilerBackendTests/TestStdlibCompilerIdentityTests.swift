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

#if !canImport(Darwin)
@testable import CompilerBackend
import Testing
#endif

@Suite
struct TestStdlibCompilerIdentityFramingTests {
    @Test
    func diagnosticSemaTimingDoesNotInvalidateCompilerEnvironment() {
        let base = ["SDKROOT": "/sdk", "KSWIFTK_OPTIMIZE_COMPILER_CORE": "0"]
        let original = TestStdlibCompilerIdentity.environmentFingerprint(base)
        for timing in ["0", "1"] {
            var environment = base
            environment["KSWIFTK_TEST_SEMA_TIMING"] = timing
            #expect(TestStdlibCompilerIdentity.environmentFingerprint(environment) == original)
            environment["SDKROOT"] = "/other"
            #expect(TestStdlibCompilerIdentity.environmentFingerprint(environment) != original)
        }
        var semanticChange = base
        semanticChange["KSWIFTK_OPTIMIZE_COMPILER_CORE"] = "1"
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(semanticChange) != original)
    }

    @Test
    func ciTestSourceSelectionDoesNotInvalidateCompilerEnvironment() {
        let base = [
            "SDKROOT": "/sdk",
            "KSWIFTK_OPTIMIZE_COMPILER_CORE": "0",
            "KSWIFTK_KIR_VERIFY": "1",
        ]
        let original = TestStdlibCompilerIdentity.environmentFingerprint(base)
        for sources in [
            #"{"CompilerBackendTests":["Strings.swift"]}"#,
            #"{"CompilerBackendTests":["ResultAndThrowable.swift"]}"#,
        ] {
            var environment = base
            environment["KSWIFTK_CI_TEST_SOURCES_JSON"] = sources
            #expect(TestStdlibCompilerIdentity.environmentFingerprint(environment) == original)
            for (key, value) in [
                ("SDKROOT", "/other"),
                ("KSWIFTK_OPTIMIZE_COMPILER_CORE", "1"),
                ("KSWIFTK_KIR_VERIFY", "0"),
            ] {
                var changed = environment
                changed[key] = value
                #expect(TestStdlibCompilerIdentity.environmentFingerprint(changed) != original)
            }
        }
    }

    @Test
    func fingerprintsLengthPrefixedUTF8AndRelevantEnvironmentOnly() {
        var environment = [
            "KSWIFTK_CUSTOM": "é漢字\0",
            "SDKROOT": "/sdk:🚄",
            "LD_PRELOAD": "",
            "KSWIFTK_Z": "e\u{301}",
            "KSWIFTK_STDLIB_JOBS": "4",
            "KSWIFTK_DAEMON_SOCKET": "ignored",
            "UNRELATED": "ignored",
        ]
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(environment)
            == "4989b4051b8574f10a9885e2dd5320ff5847bc15b51c6b4113a1fe201a9b7b53")
        environment["KSWIFTK_STDLIB_JOBS"] = "8"
        environment["UNRELATED"] = "changed"
        environment["SWIFT_TEST_FOCUSED_SOURCES_JSON"] = #"{"CompilerBackendTests":["Focused.swift"]}"#
        environment["KSWIFTK_CI_TEST_SOURCES_JSON"] = #"{"CompilerBackendTests":["CI.swift"]}"#
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(environment)
            == "4989b4051b8574f10a9885e2dd5320ff5847bc15b51c6b4113a1fe201a9b7b53")
        environment["KSWIFTK_CUSTOM"] = "new"
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(environment)
            == "2c7d7ecf1e4d07ae5f4ec6331302d433fe2a83248afa93158e588a761f9e6e4c")
        #expect(TestStdlibCompilerIdentity.environmentFingerprint(["HOME": "ignored"])
            == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }
}
