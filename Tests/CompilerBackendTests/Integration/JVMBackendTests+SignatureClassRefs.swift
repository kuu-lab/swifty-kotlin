@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test func emitsGenericSignatureWhenClassReferencesOutgrowTheScanBuffer() throws {
        try withWorkspace { root in
            let result = try compile(
                "fun identity(values: List<String>): List<String> = values", root: root, mode: .jvmClass
            )
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let readback = try javap(["-v", "-classpath", classes, "HelloKt"])
            #expect(readback.stdout.contains("(Ljava/util/List<Ljava/lang/String;>;)Ljava/util/List<Ljava/lang/String;>;"))
        }
    }
}
