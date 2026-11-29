#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4661CharIsDefinedResolvesAndMatchesRuntimeParity(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println('A'.isDefined())
                println('\u0378'.isDefined())
                println('\uD800'.isDefined())
            }
            """#
            try runRuntimeParity(source, expected: "true\nfalse\ntrue\n", mode: mode, root: root)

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
