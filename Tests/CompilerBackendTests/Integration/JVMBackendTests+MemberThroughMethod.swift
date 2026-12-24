#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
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
