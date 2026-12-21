#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func kuu2911StringSliceAndCodePointAt() throws {
        try withWorkspace { root in
            try runM11(#"""
            fun main() {
                println("kotlin".slice(0..2))
                println("kotlin".slice(listOf(0, 2)))
                println("a".codePointAt(0))
            }
            """#, expected: "kot\nkt\n97\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func m18ConcatenationTemplatesAndEvaluationOrder() throws {
        try withWorkspace { root in
            try runM11(#"""
            class Text(val n: Int) {
                override fun toString(): String { println("str$n"); return "T$n" }
            }
            fun make(n: Int): Text { println("arg$n"); return Text(n) }
            fun effect() { println("effect") }
            @JvmInline value class U(val value: UInt)
            fun <T> render(value: T): String = "<$value>"
            fun main() {
                val name = "界"; val n = 42
                println("hello $name: ${n + 1}")
                println("" + make(1) + make(2))
                println("${make(3)}:${make(4)}")
                println("unit=${effect()}")
                val missing: String? = null; println(missing + "x"); println("$missing")
                println("$n/${1.5}/${true}/${'界'}/${255u.toUByte()}/${ULong.MAX_VALUE}")
                println(render(U(4294967295u)))
                println("escape\n\t\"\$name")
                println("${"nested=$n"}")
                val chars = charArrayOf('A', 'B'); val ints = intArrayOf(1, 2)
                println("$chars".startsWith("[C@")); println(("" + ints).startsWith("[I@"))
                println('A' + "BC")
                var x = 1; val text = "${x++}/${x++}/$x"; println(text)
            }
            """#, expected: "hello 界: 43\narg1\nstr1\narg2\nstr2\nT1T2\narg3\nstr3\narg4\nstr4\nT3:T4\neffect\nunit=kotlin.Unit\nnullx\nnull\n42/1.5/true/界/255/18446744073709551615\n<U(value=4294967295)>\nescape\n\t\"$name\nnested=42\ntrue\ntrue\nABC\n1/2/3\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func m18JavaAndOfficialKotlinStringConsumers() throws {
        try withWorkspace { root in
            let result = try compile(#"""
            package api
            import kotlin.coroutines.*
            const val GREETING: String = "hel${"lo"}"
            fun greet(name: String?, n: Int = 2): String = "${name.orEmpty().uppercase()}:${"x".repeat(n)}"
            class Renderer(val prefix: String) { fun render(value: Any?): String = "$prefix:$value" }
            inline fun decorate(value: String, action: (String) -> String): String = "[${action(value).trim()}]"
            inline fun <reified T> describe(value: T): String = "${T::class.simpleName}:$value"
            class Gate {
                var pending: Continuation<String>? = null
                suspend fun await(): String = suspendCoroutine { pending = it }
                fun release(value: String) { pending!!.resume(value) }
            }
            inline suspend fun delayed(gate: Gate): String = "before:${gate.await()}:after"
            fun read(sequence: CharSequence, action: () -> Unit): String {
                var result = ""
                for (c in sequence) { result += c; action() }
                return result
            }
            """#, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try #"""
            package consumer
            import api.*
            import kotlin.coroutines.*
            fun early(): String { decorate("x") { return "early:$it" }; return "bad" }
            fun main() {
                println(GREETING); println(greet("界")); println(greet(null, 0)); println(Renderer("value").render(4294967295u))
                println(decorate(" x ") { it.uppercase() }); println(early()); println(describe(255u.toUByte()))
                val gate = Gate()
                val work: suspend () -> String = { delayed(gate) }
                work.startCoroutine(object: Continuation<String> {
                    override val context: CoroutineContext = EmptyCoroutineContext
                    override fun resumeWith(result: Result<String>) { println(result.getOrThrow()) }
                })
                println("paused"); gate.release("ready")
                val grow = StringBuilder("a")
                println(read(grow) { if (grow.length == 1) grow.append('b') })
                val shrink = StringBuilder("abc")
                println(read(shrink) { shrink.setLength(1) })
            }
            """#.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "consumer.ConsumerKt"]).stdout == "hello\n界:xx\n:\nvalue:4294967295\n[X]\nearly:x\nUByte:255\npaused\nbefore:ready:after\nab\na\n")
            }
            try #"""
            public class JavaConsumer {
                public static void main(String[] args) {
                    System.out.println(api.HelloKt.GREETING);
                    System.out.println(api.HelloKt.greet("java", 3));
                    System.out.println(new api.Renderer("value").render(null));
                }
            }
            """#.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "hello\nJAVA:xxx\nvalue:null\n")
        }
    }

    @Test(arguments: [
        #"fun main() { println("${missing}") }"#,
        #"fun main() { val s: String? = null; println(s.length) }"#,
        #"fun main() { "x"[0] = 'a' }"#,
        #"fun main() { println("x".substring("bad")) }"#,
        #"fun main() { println("x".replace("a")) }"#,
        #"fun main() { println("x".substring(unknown = 1)) }"#,
        #"fun main() { println("x" + 1) trailing }"#,
    ])
    func m18InvalidTextProgramsPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

}
#endif
