@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test func emitsGenericSignatureWhenClassReferencesOutgrowTheScanBuffer() throws {
        try withWorkspace { root in
            let result = try compile(
                "fun identity(values: List<String>): List<String> = values", root: root, mode: .jvmClass
            )
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let classFile = root.appendingPathComponent("classes/HelloKt.class")
            var reader = JVMClassReader(bytes: Array(try Data(contentsOf: classFile)))
            let info = try reader.read()
            let signature = try #require(info.methods.first { $0.name == "identity" }?.genericSignature)
            #expect(signature.contains("Ljava/util/List<"))
            #expect(LeanSignatureClassRefsPlanner.classReferences(in: signature) == ["java/util/List", "java/lang/String"])

            let bytes = signature.utf8.map(UInt64.init)
            let output = try #require(LeanParser.signatureClassRefs([UInt64(bytes.count)] + bytes, outputCapacity: 1))
            #expect(output.count > 1)
        }
    }
}
