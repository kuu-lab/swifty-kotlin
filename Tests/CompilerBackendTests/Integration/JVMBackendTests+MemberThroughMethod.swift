#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func descriptorPlanDecoderDistinguishesMalformedAndUnavailable() throws {
        // Lean plans describe valid byte slices; the scalar module does not
        // implement a competing grammar.
        let (parameters, result) = try JVMDescriptorDecoder.decode("(I[Z)Ljava/lang/String;") { bytes in
            #expect(String(decoding: bytes, as: UTF8.self) == "(I[Z)Ljava/lang/String;")
            return [2, 4, bytes.count]
        }
        #expect(parameters == [.int, .reference("[Z", nullable: true)])
        #expect(result == .reference("java/lang/String", nullable: true))
        #expect(throws: JVMDescriptorDecoder.Failure.malformed) {
            _ = try JVMDescriptorDecoder.decode("()") { _ in [] }
        }
        #expect(throws: JVMDescriptorDecoder.Failure.malformed) {
            _ = try JVMDescriptorDecoder.decode("(I)V") { _ in [0, 4] }
        }
        #expect(throws: JVMDescriptorDecoder.Failure.bridgeUnavailable) {
            _ = try JVMDescriptorDecoder.decode("()V") { _ in nil }
        }
    }

    @Test
    func methodDescriptorBoundariesAgreeWithClassReader() throws {
        let deepArray = String(repeating: "[", count: 255)
        let valid = [
            "()V", "(BSCIJFDZ)I", "([[ILpkg/Outer$Inner;)[[Ljava/lang/String;",
            "(L_0/A1;)[Z", "()\(deepArray)I",
        ]
        let invalid = [
            "", "(", "()", "()VI", "()Ldep/C", "(Ldep/C)V", "(V)I", "()[V",
            "()L;", "()L/a;", "()La//b;", "()La$1;", "()Ldep/\u{212A};", "()\(deepArray)[I",
        ]
        for (expectedValid, descriptors) in [(true, valid), (false, invalid)] {
            for var descriptor in descriptors {
                try descriptor.withUTF8 { bytes in
                    let ends = try #require(LeanParser.methodDescriptorEnds(bytes))
                    #expect(!ends.isEmpty == expectedValid)
                }
                let actual = try? JVMDescriptor.parse(descriptor)
                #expect((actual != nil) == expectedValid)
                if let (params, result) = actual {
                    #expect("(" + params.map(\.descriptor).joined() + ")" + result.descriptor == descriptor)
                }
            }
        }
    }
}
#endif
