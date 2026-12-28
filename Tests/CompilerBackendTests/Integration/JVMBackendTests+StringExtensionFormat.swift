#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringExtensionFormatUsesPublicJDKOverloads() throws {
        let source = """
        import java.util.Locale
        fun main() {
            val trace = StringBuilder()
            fun formatString(): String { trace.append("R"); return "%s|%,d|%s" }
            fun locale(): Locale { trace.append("L"); return Locale.US }
            val values = arrayOf<Any?>("first", 1234)
            fun spread(): Array<Any?> { trace.append("S"); return values }
            fun suffix(): String { trace.append("A"); values[0] = "changed"; return "tail" }
            println(formatString().format(locale(), *spread(), suffix()))
            println(trace.toString())
            println("%s:%d".format("item", 3))
            println("%,d".format(Locale.forLanguageTag("de-DE"), 1234))
            println("%.2f".format(locale = null, 1.5))
            println("plain".format())
        }
        """
        try withWorkspace { root in
            try runRuntimeParity(source, expected: "first|1,234|tail\nRLSA\nitem:3\n1.234\n1.50\nplain\n", mode: .jvmClass, root: root)
            for output in ["official-classes", "own-classes", "reference.jar"] {
                let bytecode = try javap(["-c", "-classpath", root.appendingPathComponent(output).path, "HelloKt"])
                try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
                #expect(bytecode.stdout.contains("java/lang/String.format:(Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/String;"))
                #expect(bytecode.stdout.contains("java/lang/String.format:(Ljava/util/Locale;Ljava/lang/String;[Ljava/lang/Object;)Ljava/lang/String;"))
            }
        }
    }

    @Test
    func stringExtensionFormatRespectsUserOverload() throws {
        let source = """
        import java.util.Locale

        private fun String.format(value: Int): String = "user:" + this + ":" + value

        fun main() {
            println("plain".format(7))
            println("%s".format("item"))
            println("%,d".format(Locale.US, 1234))
        }
        """
        try withWorkspace { root in
            try runRuntimeParity(source, expected: "user:plain:7\nitem\n1,234\n", mode: .jvmClass, root: root)
        }
    }
}
#endif
