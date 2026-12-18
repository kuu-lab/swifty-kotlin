#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledBase64UsesOwnStdlibWithDefaultArguments() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            import kotlin.io.encoding.Base64
            fun main() {
                println(Base64.decode("44GC").decodeToString())
                println(Base64.decode("!QQ==!", startIndex = 1, endIndex = 5).decodeToString())
                println(Base64.encodeToByteArray(byteArrayOf(65)).decodeToString())
                println(Base64.encodeToAppendable(byteArrayOf(65), StringBuilder("prefix ")))
                println(Base64.UrlSafe.withPadding(Base64.PaddingOption.ABSENT).encode(byteArrayOf(-1)))
                try {
                    Base64.decode("QR==")
                } catch (_: IllegalArgumentException) {
                    println("invalid")
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Base64Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Base64Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "Base64ProbeKt"])
            #expect(run.stdout == "あ\nA\nQQ==\nprefix QQ==\n_w\ninvalid\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func booleanNotMemberMatchesUnaryNot() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            data class Row(val visible: Boolean)
            class Custom { fun not(): String = "custom" }
            fun negate(value: Boolean?): Boolean? = value?.not()
            fun main() {
                println(Row(false).visible.not())
                println(Row(true).visible.not())
                println(negate(true))
                println(negate(null))
                println(Custom().not())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [own.path], expected: "true\nfalse\nfalse\nnull\ncustom\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func boundedAnonymousOverridesExposeErasedBridges(mode: EmitMode) throws {
        try assertJVM(
            try diffCaseSource("jvm_bounded_comparator_bridge.kt", file: #filePath),
            "1\n3\ncomparator cast\nmeasure cast\n",
            mode: mode
        )
    }
}

extension JVMBackendTests {
    @Test
    func boxedJavaBeanPropertiesPreserveNullAndPhysicalDescriptors() throws {
        try withWorkspace { root in
            try """
            package fixture;
            public class Binding {
                private Integer itemCount;
                public Integer getItemCount() { return itemCount; }
                public void setItemCount(Integer value) { itemCount = value; }
                public void setItemCount(int value) { throw new AssertionError("wrong descriptor"); }
            }
            """.write(to: root.appendingPathComponent("Binding.java"), atomically: true, encoding: .utf8)
            let classes = root.appendingPathComponent("classes").path
            let javac = try jvmTool("javac", ["--release", "8", "-d", classes, "Binding.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let source = """
            import fixture.Binding
            fun main() {
                val binding = Binding()
                val before: Int? = binding.itemCount
                println(before)
                binding.itemCount = 12
                val count: Int = binding.itemCount
                println(count)
                binding.itemCount = null
                println(binding.itemCount == null)
            }
            """
            try assertJVMOutputInWorkspace(source, root: root, expected: "null\n12\ntrue\n", moduleName: "M22", inputName: "Main.kt", classpath: [classes], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
        }
    }
}
#endif
