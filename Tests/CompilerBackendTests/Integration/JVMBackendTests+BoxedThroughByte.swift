#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func javaBoxedParametersAreDistinctFromPrimitiveOverloads() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            try """
            package java.lang; public final class Boolean {}
            """.write(to: root.appendingPathComponent("Boolean.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class BoxedSwitch {
                public static void enabled(boolean flag) { System.out.println("primitive:" + flag); }
                public static void enabled(Boolean flag) { System.out.println("boxed:" + flag); }
                public static void boxed(Boolean flag) { System.out.println("only-boxed:" + flag); }
            }
            """.write(to: root.appendingPathComponent("BoxedSwitch.java"), atomically: true, encoding: .utf8)
            let compiled = try jvmTool("javac", ["--release", "8", "-d", "platform", "Boolean.java", "BoxedSwitch.java"], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let platform = root.appendingPathComponent("platform").path
            let classpath = [platform, library.path]
            let source = """
            import fixture.BoxedSwitch
            fun main() {
                BoxedSwitch.enabled(true)
                BoxedSwitch.boxed(null)
                BoxedSwitch.boxed(false)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "primitive:true\nonly-boxed:null\nonly-boxed:false\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func byteArrayDecodeToStringUsesUtf8AndSupportsJavaConsumer() throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println(byteArrayOf(65, 66).decodeToString())
                println(byteArrayOf(0xE3.toByte(), 0x81.toByte(), 0x82.toByte()).decodeToString())
                println(byteArrayOf().decodeToString())
                val malformed = byteArrayOf(0xC3.toByte(), 0x28)
                println(malformed.decodeToString())
            }
            """#
            try assertJVMAppOutput(root: root, sources: [("main.kt", source)], classpath: [library.path], expected: "AB\nあ\n\n\u{FFFD}(\n", expectEmptyStderr: true)

            let javaSource = #"""
            public class ByteArrayDecodeToStringJavaConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.text.StringsKt.decodeToString(new byte[] {65, 66}));
                    System.out.println(kotlin.text.StringsKt.decodeToString(new byte[] {(byte) 0xC3, 0x28}));
                }
            }
            """#
            let facadeStub = #"""
            package kotlin.text;
            public final class StringsKt {
                public static String decodeToString(byte[] bytes) { throw new AssertionError(); }
            }
            """#
            let javaSourceURL = root.appendingPathComponent("ByteArrayDecodeToStringJavaConsumer.java")
            try javaSource.write(to: javaSourceURL, atomically: true, encoding: .utf8)
            let facadeStubURL = root.appendingPathComponent("StringsKt.java")
            try facadeStub.write(to: facadeStubURL, atomically: true, encoding: .utf8)
            let javaCompileRoot = root.appendingPathComponent("java-compile")
            let javaRuntimeRoot = root.appendingPathComponent("java-runtime")
            try FileManager.default.createDirectory(at: javaCompileRoot, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: javaRuntimeRoot, withIntermediateDirectories: true)
            let javaCompilation = try javac(["-d", javaCompileRoot.path, javaSourceURL.path, facadeStubURL.path])
            #expect(javaCompilation.exitCode == 0)
            let consumerClass = javaCompileRoot.appendingPathComponent("ByteArrayDecodeToStringJavaConsumer.class")
            try FileManager.default.copyItem(
                at: consumerClass,
                to: javaRuntimeRoot.appendingPathComponent("ByteArrayDecodeToStringJavaConsumer.class")
            )
            let javaConsumer = try java(["-cp", javaRuntimeRoot.path + ":" + library.path, "ByteArrayDecodeToStringJavaConsumer"])
            #expect(javaConsumer.stdout == "AB\n\u{FFFD}(\n")
            #expect(javaConsumer.stderr.isEmpty)

            try assertJVMDiagnosticsInWorkspace("fun main() { intArrayOf(65).decodeToString() }", root: root, code: "KSWIFTK-SEMA-0024", severity: .error, forbidICE: true, classpath: [library.path])
        }
    }
}
#endif
