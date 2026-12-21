#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func callableReferenceCallByAllowsInapplicableMemberExtensions() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("callableReferenceCallByExtensionContracts.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("callableReferenceCallByExtensionContracts.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: .jvmClass, root: root)
        }
    }
}

extension JVMBackendTests {
    // KUU-4702..4707: the JVM consumer contracts declared only MIN/MAX_VALUE
    // and SIZE_* on Char.Companion, so the surrogate constants were unresolved.
}

extension JVMBackendTests {
    @Test
    func kuu4661CharIsDefinedResolvesAndMatchesRuntimeParity() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let javaSource = """
            public class JavaCharDefinedConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.text.CharsKt.isDefined('A'));
                    System.out.println(kotlin.text.CharsKt.isDefined((char) 0x0378));
                    System.out.println(kotlin.text.CharsKt.isDefined((char) 0xD800));
                }
            }
            """
            try javaSource.write(to: root.appendingPathComponent("JavaCharDefinedConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, "JavaCharDefinedConsumer.java"], root: root)
            let javaExecution = try java(["-cp", root.path + ":" + library.path, "JavaCharDefinedConsumer"])
            #expect(javaExecution.stdout == "true\nfalse\ntrue\n")
            #expect(javaExecution.stderr.isEmpty)
        }
    }
}
#endif
