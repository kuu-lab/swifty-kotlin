@testable import CompilerCore
import Testing

@Suite
struct JVMClassReaderNestingTests {
    @Test
    func limitsNestedAnnotationValuesAtTheSameDepthAsArrays() throws {
        func annotations(depth: Int) -> JVMClassReader {
            let nested: [UInt8] = [0, 1, 0, 1, 0, 2, 64]
            var bytes: [UInt8] = [0, 1]
            bytes.append(contentsOf: repeatElement(nested, count: depth).joined())
            bytes.append(contentsOf: [0, 1, 0, 0])
            return JVMClassReader(bytes: bytes, strings: [1: "Lexample/Nested;", 2: "value"])
        }
        var limited = annotations(depth: 63)
        #expect(try limited.readAnnotations().count == 1)
        var excessive = annotations(depth: 64)
        #expect(throws: JVMClassReader.Invalid.self) { try excessive.readAnnotations() }
    }

    @Test
    func limitsNestedReferencesInClassSignatures() throws {
        func signature(depth: Int) -> String {
            String(repeating: "Ljava/util/List<", count: depth)
                + "Ljava/lang/String;"
                + String(repeating: ">;", count: depth)
        }
        #expect(try JVMClassReader.classSignature(signature(depth: 63)).supertypes.count == 1)
        #expect(throws: JVMClassReader.Invalid.self) {
            try JVMClassReader.classSignature(signature(depth: 64))
        }
    }
}
