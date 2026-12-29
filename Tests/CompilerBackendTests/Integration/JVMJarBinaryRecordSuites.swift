#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct JVMJarRecordsTests {
    @Test
    func jarMatchesGoldenBytesAndReaderOrder() throws {
        let golden = try #require(Data(base64Encoded: """
            UEsDBBQAAAgAAAAAIQBfEijXMAAAADAAAAAUAAAATUVUQS1JTkYvTUFOSUZFU1QuTUZNYW5pZmVz
            dC1WZXJzaW9uOiAxLjANCk1haW4tQ2xhc3M6IGRlbW8uTWFpbg0KDQpQSwMEFAAACAAAAAAhAB1X
            HbUEAAAABAAAAA8AAABkZW1vL01haW4uY2xhc3PK/rq+UEsDBBQAAAgAAAAAIQAdgLxVAwAAAAMA
            AAANAAAAZGVtby/DqS5jbGFzcwECA1BLAwQUAAAIAAAAACEAdCPfVQIAAAACAAAAGwAAAE1FVEEt
            SU5GL2RlbW8ua290bGluX21vZHVsZQQFUEsBAhQAFAAACAAAAAAhAF8SKNcwAAAAMAAAABQAAAAA
            AAAAAAAAAAAAAAAAAE1FVEEtSU5GL01BTklGRVNULk1GUEsBAhQAFAAACAAAAAAhAB1XHbUEAAAA
            BAAAAA8AAAAAAAAAAAAAAAAAYgAAAGRlbW8vTWFpbi5jbGFzc1BLAQIUABQAAAgAAAAAIQAdgLxV
            AwAAAAMAAAANAAAAAAAAAAAAAAAAAJMAAABkZW1vL8OpLmNsYXNzUEsBAhQAFAAACAAAAAAhAHQj
            31UCAAAAAgAAABsAAAAAAAAAAAAAAAAAwQAAAE1FVEEtSU5GL2RlbW8ua290bGluX21vZHVsZVBL
            BQYAAAAABAAEAAMBAAD8AAAAAAA=
            """, options: .ignoreUnknownCharacters))
        let archive = try JVMJarArchive.emit(
            className: "demo/Main", classFile: Data([0xca, 0xfe, 0xba, 0xbe]),
            module: ("META-INF/demo.kotlin_module", Data([4, 5])),
            classes: [("demo/é.class", Data([1, 2, 3]))]
        )
        #expect(archive == golden)
        try checkReaders(archive, expected: ["20:48", "15:4", "13:3", "27:2"])
    }

    @Test(arguments: [0, 1, 70, 71, 139, 140, 4096])
    func typedManifestMatchesPackedLayoutAndPhysicalLines(count: Int) throws {
        let mainLine = (0..<count).map { UInt8(truncatingIfNeeded: 65 + $0 % 26) }
        for hasMain in [false, true] {
            var expected = Array("Manifest-Version: 1.0\r\n".utf8)
            if hasMain, !mainLine.isEmpty {
                expected.append(contentsOf: mainLine.prefix(70))
                expected.append(contentsOf: [13, 10])
                for start in stride(from: 70, to: mainLine.count, by: 69) {
                    expected.append(32)
                    expected.append(contentsOf: mainLine[start..<min(start + 69, mainLine.count)])
                    expected.append(contentsOf: [13, 10])
                }
            }
            expected.append(contentsOf: [13, 10])
            let result = try #require(LeanManifestWrap.wrap(mainLine: mainLine, hasMain: hasMain))
            #expect(result == expected.map(UInt64.init))
            if !mainLine.isEmpty {
                let packed = [UInt64(count)] + mainLine.map(UInt64.init) + [hasMain ? 1 : 0]
                #expect(LeanManifestWrap.wrap(packed) == result)
            }
        }
    }

    @Test
    func packedManifestCompatibilityRetainsMalformedAndWordSemantics() throws {
        #expect(LeanManifestWrap.wrap([]) == nil)
        #expect(LeanManifestWrap.wrap([1]) == nil)
        #expect(LeanManifestWrap.wrap([2, 65, 1]) == nil)
        let header = "Manifest-Version: 1.0\r\n".utf8.map { UInt64($0) }
        #expect(LeanManifestWrap.wrap([1, 256, 2, 99]) == header + [256, 13, 10, 13, 10])
    }

    @Test
    func longUTF8NameAndEmptyArchive() throws {
        let name = String(repeating: "é", count: 125)
        let archive = try JVMJarArchive.emit(entries: [(name, Data())])
        let local = Data([0x50, 0x4b, 3, 4, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0,
                          0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 250, 0, 0, 0])
        let central = Data([0x50, 0x4b, 1, 2, 20, 0, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0,
                            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 250, 0, 0, 0, 0, 0, 0, 0,
                            0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        let end = Data([0x50, 0x4b, 5, 6, 0, 0, 0, 0, 1, 0, 1, 0, 40, 1, 0, 0, 24, 1, 0, 0, 0, 0])
        #expect(archive == local + Data(name.utf8) + central + Data(name.utf8) + end)
        try checkReaders(archive, expected: ["250:0"])

        let empty = try JVMJarArchive.emit(entries: [])
        #expect(empty == Data([0x50, 0x4b, 5, 6] + Array(repeating: 0, count: 18)))
        try checkReaders(empty, expected: [])
    }

    @Test
    func zipLimitsAndDuplicateNames() throws {
        let name = String(repeating: "é", count: 32_767) + "x"
        let maxNameArchive = try JVMJarArchive.emit(entries: [(name, Data())])
        let filename = Data(name.utf8)
        let local = Data([0x50, 0x4b, 3, 4, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0,
                          0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 0, 0])
        let central = Data([0x50, 0x4b, 1, 2, 20, 0, 20, 0, 0, 8, 0, 0, 0, 0, 0x21, 0,
                            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 0, 0, 0, 0, 0, 0,
                            0, 0, 0, 0, 0, 0, 0, 0, 0, 0])
        let end = Data([0x50, 0x4b, 5, 6, 0, 0, 0, 0, 1, 0, 1, 0, 45, 0, 1, 0, 29, 0, 1, 0, 0, 0])
        #expect(maxNameArchive == local + filename + central + filename + end)

        let entries = (0 ..< Int(UInt16.max)).map { ("e\($0)", Data()) }
        let maxEntriesArchive = try JVMJarArchive.emit(entries: entries)
        #expect(maxEntriesArchive.suffix(22).dropFirst(8).prefix(4) == Data(repeating: 0xff, count: 4))

        let overlong = #expect(throws: JVMEmissionError.self) {
            try JVMJarArchive.emit(entries: [(name + "x", Data())])
        }
        #expect(overlong?.description == "JVM JAR exceeds the supported ZIP size limits.")
        let excessEntries = #expect(throws: JVMEmissionError.self) {
            try JVMJarArchive.emit(entries: entries + [("extra", Data())])
        }
        #expect(excessEntries?.description == "JVM JAR entry limit exceeded.")
        let duplicate = #expect(throws: JVMEmissionError.self) {
            try JVMJarArchive.emit(className: "A", classFile: Data(), classes: [("A.class", Data())])
        }
        #expect(duplicate?.description == "Duplicate JVM JAR entry: A.class.")
    }

    @Test
    func packedManifestAcceptsZeroLengthForEitherFlag() throws {
        let expected = "Manifest-Version: 1.0\r\n\r\n".utf8.map { UInt64($0) }
        let inputs: [[UInt64]] = [[0, 0], [0, 1], [0, 2, 99]]
        for input in inputs {
            let result = try #require(LeanManifestWrap.wrap(input))
            #expect(result == expected)
        }
        #expect(LeanManifestWrap.wrap([0]) == nil)
    }

    private func checkReaders(_ archive: Data, expected: [String]) throws {
        let jvm = JVMBackendTests()
        try jvm.withWorkspace { root in
            let jar = root.appendingPathComponent("archive.jar")
            try archive.write(to: jar)
            do {
                _ = try CommandRunner.run(
                    executable: "/usr/bin/unzip", arguments: ["-tq", jar.path],
                    environmentOverrides: ["LC_ALL": "C"], timeout: 20
                )
                #expect(!expected.isEmpty)
            } catch CommandRunnerError.nonZeroExit(let result) {
                let output = result.stdout + result.stderr
                #expect(result.exitCode == 1)
                if expected.isEmpty {
                    #expect(output.contains("zipfile is empty"))
                } else {
                    Issue.record("unzip failed: \(output)")
                }
            }

            let reader = root.appendingPathComponent("ReadJar.java")
            try """
            import java.nio.charset.StandardCharsets;
            import java.util.jar.JarFile;

            class ReadJar {
                public static void main(String[] args) throws Exception {
                    try (JarFile jar = new JarFile(args[0])) {
                        var entries = jar.entries();
                        while (entries.hasMoreElements()) {
                            var entry = entries.nextElement();
                            try (var stream = jar.getInputStream(entry)) {
                                byte[] bytes = stream.readAllBytes();
                                var crc = new java.util.zip.CRC32();
                                crc.update(bytes);
                                if (crc.getValue() != entry.getCrc()) throw new AssertionError(entry);
                                System.out.println(entry.getName().getBytes(StandardCharsets.UTF_8).length
                                                   + ":" + bytes.length);
                            }
                        }
                    }
                }
            }
            """.write(to: reader, atomically: true, encoding: .utf8)
            let java = try jvm.java([reader.path, jar.path])
            #expect(java.exitCode == 0, "\(java.stderr)")
            #expect(java.stdout.split(separator: "\n").map(String.init) == expected)
        }
    }
}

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
