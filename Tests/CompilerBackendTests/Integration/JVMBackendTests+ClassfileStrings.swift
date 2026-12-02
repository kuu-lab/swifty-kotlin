#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importsModifiedUTF8StringConstants() throws {
        try withWorkspace { root in
            let source = #"""
            package dep;
            public class Text {
                public static final String ASCII = "constant";
                public static final String EMPTY = "";
                public static final String MIXED = "a\0é😀";
            }
            """#
            let input = root.appendingPathComponent("Text.java")
            let classes = root.appendingPathComponent("classes")
            try source.write(to: input, atomically: true, encoding: .utf8)
            let javacResult = try javac(["--release", "8", "-encoding", "UTF-8", "-d", classes.path, input.path])
            try #require(javacResult.exitCode == 0, "\(javacResult.stderr)")
            let index = try JVMClasspathIndex.load([classes.path])
            let info = try #require(index.classes["dep/Text"])
            let strings = info.fields.reduce(into: [String: String]()) { result, field in
                if case let .string(value)? = field.constantValue {
                    result[field.name] = value
                }
            }
            #expect(strings == ["ASCII": "constant", "EMPTY": "", "MIXED": "a\u{0}é😀"])

            let pool = JVMConstantPool()
            _ = try pool.utf8("a\u{0}é😀")
            var bytes = JVMBytes()
            pool.write(to: &bytes)
            let javaClass = try Data(contentsOf: classes.appendingPathComponent("dep/Text.class"))
            #expect(javaClass.range(of: Data(bytes.data.dropFirst(2))) != nil)
        }
    }

    @Test
    func modifiedUTF8MatchesLegacyWriterForEveryUTF16Unit() throws {
        #expect(try JVMModifiedUTF8.encode([]).isEmpty)
        for start in stride(from: 0, to: 0x1_0000, by: 0x4000) {
            let units = (start ..< start + 0x4000).map { UInt16($0) }
            // The previous Swift encoder provides a byte-for-byte oracle, including lone surrogates.
            var legacy: [UInt8] = []
            for unit in units {
                switch unit {
                case 1 ... 0x7F:
                    legacy.append(UInt8(unit))
                case 0 ... 0x7FF:
                    legacy.append(UInt8(0xC0 | (unit >> 6)))
                    legacy.append(UInt8(0x80 | (unit & 0x3F)))
                default:
                    legacy.append(UInt8(0xE0 | (unit >> 12)))
                    legacy.append(UInt8(0x80 | ((unit >> 6) & 0x3F)))
                    legacy.append(UInt8(0x80 | (unit & 0x3F)))
                }
            }
            let bytes = try JVMModifiedUTF8.encode(units)
            #expect(bytes == legacy)
            #expect(try legacy.withUnsafeBufferPointer(JVMModifiedUTF8.decode) == units)
        }
    }

    @Test
    func modifiedUTF8ConstantPoolEnforcesByteLength() throws {
        let value = String(repeating: "a", count: 65_529) + "😀"
        let pool = JVMConstantPool()
        _ = try pool.utf8(value)
        var bytes = JVMBytes()
        pool.write(to: &bytes)
        #expect(Array(bytes.data.prefix(5)) == [0, 2, 1, 0xFF, 0xFF])
        #expect(bytes.data.count == 5 + 65_535)
        #expect(Array(bytes.data.suffix(6)) == [0xED, 0xA0, 0xBD, 0xED, 0xB8, 0x80])
        #expect(throws: JVMEmissionError.self) {
            _ = try pool.utf8(value + "a")
        }
        #expect(throws: JVMEmissionError.self) {
            _ = try pool.utf8(String(repeating: "a", count: 65_536))
        }
    }

    @Test
    func modifiedUTF8PreservesLegacyReaderResultsAndOffsets() throws {
        // The old reader accepted overlong two- and three-byte encodings.
        let overlong: [UInt8] = [0xC1, 0x81, 0xE0, 0x80, 0x80]
        #expect(try overlong.withUnsafeBufferPointer(JVMModifiedUTF8.decode) == [0x41, 0])

        let cases: [(length: UInt8, bytes: [UInt8], consumed: Int)] = [
            (1, [], 0),                          // Truncated entry
            (2, [0x41, 0], 2),                   // Raw NUL after ASCII
            (1, [0x80], 1),                      // Continuation as a leading byte
            (4, [0xF0, 0x9F, 0x98, 0x80], 1),    // Four-byte UTF-8
            (1, [0xC2, 0x80], 1),                // Two-byte sequence crosses entry boundary
            (2, [0xC2, 0x41], 2),                // Invalid continuation
            (2, [0xE2, 0x82, 0xAC], 1),          // Three-byte sequence crosses entry boundary
            (3, [0xE2, 0x41, 0x80], 3),          // Invalid second byte
            (3, [0xE2, 0x82, 0x41], 3),          // Invalid third byte
        ]
        try withWorkspace { root in
            let file = root.appendingPathComponent("Broken.class")
            let header: [UInt8] = [0xCA, 0xFE, 0xBA, 0xBE, 0, 0, 0, 52, 0, 2, 1, 0]
            for (length, bytes, consumed) in cases {
                let classFile = Data(header + [length] + bytes)
                try classFile.write(to: file)
                do {
                    _ = try JVMClasspathIndex.load([root.path])
                    Issue.record("Expected invalid modified UTF-8 to be rejected: \(bytes)")
                } catch let error as JVMFrontendError {
                    #expect(error.message == "Cannot read JVM class Broken.class at offset \(13 + consumed)/\(classFile.count): Invalid()")
                }
            }
        }
    }
}
#endif
