#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func kotlinStringDoesNotExposeJavaStaticMembers() throws {
        try withWorkspace { root in
            try assertJVMDiagnosticsInWorkspace("fun main() { String.valueOf(5) }", root: root, messageContains: "valueOf", mode: .jvmClass)

            let instanceResult = try compile("fun main() { String(\"text\").getChars(0, 1, CharArray(1), 0) }", root: root, mode: .jvmClass)
            #expect(instanceResult.0 != 0)
        }
    }

    @Test
    func javaLangStringRemainsDistinctFromKotlinString() throws {
        try withWorkspace { root in
            let result = try compile("fun accept(value: java.lang.String) {}; fun main() { accept(\"text\") }", root: root, mode: .jvmClass)
            #expect(result.0 != 0)
        }
    }
}
#endif
