#if canImport(Testing)
@testable import CompilerBackend
import CompilerCore
import Foundation
import Testing

@Suite
struct JVMJarCRC32Tests {
    @Test(arguments: [0, 256, (1 << 20) - 1, 1 << 20, (1 << 20) + 1, (2 << 20) + 319])
    func resourceChecksumMatchesBitwiseReference(size: Int) throws {
        var storage = Data([0xA5])
        storage.append(contentsOf: (0..<size).map { index in
            UInt8(truncatingIfNeeded: index ^ (index >> 8) ^ (index >> 16))
        })
        let payload = storage.dropFirst()
        let expected = Self.bitwiseCRC32(payload)

        #expect(LeanCRC32.checksum(of: payload) == expected)
        let archive = try ZipArchive(data: JVMJarArchive.emit(
            className: "Main", classFile: Data(), module: ("payload.bin", payload)
        ))
        let entry = try #require(archive.entry(named: "payload.bin"))
        #expect(entry.crc32 == expected)
        #expect(try Data(archive.contents(of: entry)) == payload)
    }

    @Test
    func compiledJarEntriesMatchBitwiseReference() throws {
        let backend = JVMBackendTests()
        try backend.withWorkspace { root in
            let (exitCode, diagnostics) = try backend.compile("fun main() = println(\"CRC32\")", root: root, mode: .jvmJar)
            try #require(exitCode == 0, "\(diagnostics.map(\.message))")
            let archive = try ZipArchive(data: Data(contentsOf: root.appendingPathComponent("hello.jar")))
            try #require(archive.entry(named: "HelloKt.class") != nil)
            try #require(archive.entry(named: "META-INF/MANIFEST.MF") != nil)

            for entry in archive.entries {
                let payload = try Data(archive.contents(of: entry))
                #expect(entry.crc32 == Self.bitwiseCRC32(payload), "\(entry.name)")
            }
        }
    }

    private static func bitwiseCRC32(_ payload: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in payload {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ ((crc & 1) == 0 ? 0 : 0xEDB88320)
            }
        }
        return ~crc
    }
}
#endif
