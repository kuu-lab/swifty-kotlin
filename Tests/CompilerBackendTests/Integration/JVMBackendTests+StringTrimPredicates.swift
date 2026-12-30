#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func stringTrimPredicatesPreserveInlineSemanticsAndJavaSignatures() throws {
        let source = #"""
            fun early(s: String): String {
                s.trim(predicate = { if (it == 'b') return "exited"; it == '!' })
                return "returned"
            }

            fun main() {
                val s = "!ab!"
                val c: CharSequence = s
                val q: String? = if (s.length > 0) s else null
                var seen = ""
                val predicate: (Char) -> Boolean = { ch -> seen = seen + ch; ch == '!' }
                val a: String = s.trim(predicate)
                val b: String = s.trimStart(predicate)
                val d: String = s.trimEnd(predicate)
                val e: CharSequence = c.trim(predicate)
                val f: CharSequence = c.trimStart(predicate)
                val g: CharSequence = c.trimEnd(predicate)
                println(a); println(b); println(d); println(e); println(f); println(g); println(seen)
                println(q?.trim { it == '!' })
                println(early("!!!b!"))
                println("a".trim(predicate))
            }
            """#
        let consumer = #"""
            import kotlin.jvm.functions.Function1;
            import kotlin.text.StringsKt;
            public final class TrimPredicateConsumer {
                public static void main(String[] args) {
                    Function1<Character, Boolean> bang = value -> value == '!';
                    String s = "!ab!";
                    CharSequence c = s;
                    System.out.println(StringsKt.trim(s, bang));
                    System.out.println(StringsKt.trimStart(s, bang));
                    System.out.println(StringsKt.trimEnd(s, bang));
                    System.out.println(StringsKt.trim(c, bang));
                    System.out.println(StringsKt.trimStart(c, bang));
                    System.out.println(StringsKt.trimEnd(c, bang));
                }
            }
            """#
        let expected = "ab\nab!\n!ab\nab\nab!\n!ab\n!a!b!a!b!a!b!a!b\nab\nexited\na\n"
        try withWorkspace { root in
            let official = try m11Runtime()
            let own = try ownStdlibLibrary().path
            try consumer.write(to: root.appendingPathComponent("TrimPredicateConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", official, "TrimPredicateConsumer.java"], root: root)
            for (i, runtime) in [official, own].enumerated() {
                let app = try m22Build(root: root, sources: [("trim.kt", source)], name: "trim-\(i).jar", classpath: runtime.components(separatedBy: ":"))
                try #require(app.1 == 0, "\(app.2.map(\.message))")
                let run = try java(["-Xverify:all", "-cp", app.0.path + ":" + runtime, "TrimKt"])
                #expect(run.exitCode == 0)
                #expect(run.stdout == expected)
                #expect(run.stderr.isEmpty)
                let binary = try java(["-Xverify:all", "-cp", root.path + ":" + runtime, "TrimPredicateConsumer"])
                #expect(binary.exitCode == 0)
                #expect(binary.stdout == "ab\nab!\n!ab\nab\nab!\n!ab\n")
                #expect(binary.stderr.isEmpty)
            }
        }
    }
}
#endif
