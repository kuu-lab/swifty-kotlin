#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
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
    func emittedJarEntriesMatchBitwiseReference() throws {
        let type = JVMClass(
            name: "Checksum", superclass: "java/lang/Object", interfaces: [], access: 0x0021,
            functions: [], properties: [], emitMetadata: false
        )
        let program = JVMProgram(
            internalClassName: type.name, sourceFileName: "Checksum.kt", functions: [],
            hasMain: false, moduleName: "Checksum", classes: [type]
        )
        let classFile = try JVMClassFile.emit(type, program: program, classIndex: .init(program))
        let archive = try ZipArchive(data: JVMJarArchive.emit(
            className: type.name, classFile: classFile, hasMain: program.hasMain
        ))
        let classEntry = try #require(archive.entry(named: "Checksum.class"))
        #expect(try Data(archive.contents(of: classEntry)) == classFile)
        try #require(archive.entry(named: "META-INF/MANIFEST.MF") != nil)

        for entry in archive.entries {
            let payload = try Data(archive.contents(of: entry))
            #expect(entry.crc32 == Self.bitwiseCRC32(payload), "\(entry.name)")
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
