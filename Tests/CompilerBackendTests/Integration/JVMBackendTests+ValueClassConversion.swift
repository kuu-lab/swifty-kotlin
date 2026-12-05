#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func valueClassConversionPreservesSourceAndClasspathCarriers() throws {
        try withWorkspace { root in
            let dependency = root.appendingPathComponent("Dependency.kt")
            try """
            package dependency
            @JvmInline value class ExternalCount(val raw: Int)
            """.write(to: dependency, atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let provider = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(provider.exitCode == 0, "\(provider.stderr)")

            let runtime = try m11Runtime()
            let (exit, diagnostics) = try compile("""
            import dependency.ExternalCount

            @JvmInline value class LocalText(val raw: String)

            @JvmName("localRoundTrip")
            fun echoLocal(value: LocalText?): LocalText? = value

            @JvmName("externalRoundTrip")
            fun echoExternal(value: ExternalCount): ExternalCount = value
            """, root: root, mode: .jvmClass, classpath: [library.path])
            try #require(exit == 0, "\(diagnostics.map(\.message))")

            let classes = root.appendingPathComponent("classes").path
            let inspection = try javap(["-c", "-p", "-s", "-classpath", classes, "HelloKt"])
            try #require(inspection.exitCode == 0, "\(inspection.stderr)")
            let methods = inspection.stdout.components(separatedBy: "\n\n")
            let local = try #require(methods.first { $0.contains("localRoundTrip(java.lang.String);") })
            #expect(local.contains("descriptor: (Ljava/lang/String;)Ljava/lang/String;"))
            #expect(local.contains(#"LocalText."box-impl":(Ljava/lang/String;)LLocalText;"#))
            #expect(local.contains(#"LocalText."unbox-impl":()Ljava/lang/String;"#))
            #expect(local.components(separatedBy: "if_acmp").count == 3)

            let external = try #require(methods.first { $0.contains("externalRoundTrip(int);") })
            #expect(external.contains("descriptor: (I)I"))
            #expect(external.contains(#"dependency/ExternalCount."box-impl":(I)Ldependency/ExternalCount;"#))
            #expect(external.contains(#"dependency/ExternalCount."unbox-impl":()I"#))

            let classpath = [classes, library.path, runtime].joined(separator: ":")
            try """
            public class Consumer {
                public static void main(String[] args) {
                    System.out.println(HelloKt.localRoundTrip("source"));
                    System.out.println(HelloKt.localRoundTrip(null));
                    System.out.println(HelloKt.externalRoundTrip(42));
                }
            }
            """.write(to: root.appendingPathComponent("Consumer.java"), atomically: true, encoding: .utf8)
            let consumer = try jvmTool("javac", ["-cp", classpath, "Consumer.java"], root: root)
            try #require(consumer.exitCode == 0, "\(consumer.stderr)")
            let execution = try java(["-cp", root.path + ":" + classpath, "Consumer"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "source\nnull\n42\n")
        }
    }
}
#endif
