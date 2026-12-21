#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func m20PairsGroupingAssociationsAndZip() throws {
        try withWorkspace { root in
            try runM11(#"""
            fun main() {
                println(listOf(1, 2).zip(listOf("a", "b")).map { (a, b) -> "$a$b" });
                println(listOf(1) zip listOf(2)); println((sequenceOf(1) zip sequenceOf(2)).toList())
                val p = "a" to 1; println(p); println(p.first); println(p.second); val (a, b) = p; println("$a:$b")
                println(p == Pair("a", 1)); println(p.copy(second = 2)); println(listOf(p).joinToString())
                val words = listOf("a", "bb", "c", "dd")
                println(words.groupBy { it.length }); println(words.groupBy({ it.length }) { it.uppercase() })
                println(words.associate { it.length to it }); println(words.associateBy { it.length })
                println(words.associateBy({ it.length }) { it.uppercase() }); println(words.associateWith { it.length })
                val (yes, no) = words.partition { it.length == 1 }; println(yes); println(no)
                println(words.zip(listOf(1, 2))); println(words.zip(arrayOf(1, 2)) { x, y -> "$x$y" })
                println(words.zipWithNext()); println(words.zipWithNext { x, y -> x + y })
                println(listOf("a", "b", "a").associateWith { if (it == "a") null else 2 })
                println(words.groupBy { if (it.length == 1) null else 2 })
                println(listOf("b" to 1, "a" to 2, "b" to 3).toMap())
                println(words.joinToString(separator = "/", prefix = "[", postfix = "]", limit = 2) { it.uppercase() })
                println(emptyList<String>().joinToString()); println(words.take(2)); println(words.drop(2))
                println(listOf(3, 1, 2, 1).distinct().sorted()); println(words.sortedBy { it.length })
                println(words.asSequence().zip(sequenceOf(1, 2)).toList())
            }
            """#, expected: "[1a, 2b]\n[(1, 2)]\n[(1, 2)]\n(a, 1)\na\n1\na:1\ntrue\n(a, 2)\n(a, 1)\n{1=[a, c], 2=[bb, dd]}\n{1=[A, C], 2=[BB, DD]}\n{1=c, 2=dd}\n{1=c, 2=dd}\n{1=C, 2=DD}\n{a=1, bb=2, c=1, dd=2}\n[a, c]\n[bb, dd]\n[(a, 1), (bb, 2)]\n[a1, bb2]\n[(a, bb), (bb, c), (c, dd)]\n[abb, bbc, cdd]\n{a=null, b=2}\n{null=[a, c], 2=[bb, dd]}\n{b=3, a=2}\n[A/BB/...]\n\n[a, bb]\n[c, dd]\n[1, 2, 3]\n[a, c, bb, dd]\n[(a, 1), (bb, 2)]\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func m20ArraysTextAndBoxedValues() throws {
        try withWorkspace { root in
            try runM11(#"""
            fun main() {
                println(arrayOf("a", "bb", "c").groupBy { it.length })
                println(intArrayOf(1, 2, 3).associate { it to it * 2 })
                println(charArrayOf('a', 'b').zip(listOf(1, 2)))
                println(uintArrayOf(0u, UInt.MAX_VALUE, 1u).groupBy { it > 0u })
                println(ubyteArrayOf(0u, 255u).associateWith { it.toInt() })
                println(ushortArrayOf(0u, 65535u).partition { it > 0u })
                val chars: CharSequence = StringBuilder("abcd")
                val parts = chars.partition { it < 'c' }; println(parts); println(parts.first.javaClass.name)
                val strings = "abcd".partition { it < 'c' }; println(strings); println(strings.first.javaClass.name)
                println("abca".groupBy { it }); println("abc".associate { it to it.code })
                println("abc".zip("XY")); println("abc".zip("XY") { a, b -> "$a$b" })
                println(intArrayOf(1, 2, 3).joinToString()); println(arrayOf("a", "b").joinToString { it.uppercase() })
                val array = uintArrayOf(1u, UInt.MAX_VALUE); val sequence = array.asSequence(); array[0] = 2u
                println(sequence.toList()); println(array.joinToString())
                println("a界".asSequence().map { it.code }.joinToString())
                println(arrayOf(1, 2).asSequence().toList()); println(charArrayOf('a', 'b').asSequence().toList())
                val elements = arrayOf(1, 2); val seq = sequenceOf(*elements, 3); elements[0] = 9; println(seq.toList())
            }
            """#, expected: "{1=[a, c], 2=[bb]}\n{1=2, 2=4, 3=6}\n[(a, 1), (b, 2)]\n{false=[0], true=[4294967295, 1]}\n{0=0, 255=255}\n([65535], [0])\n(ab, cd)\njava.lang.StringBuilder\n(ab, cd)\njava.lang.String\n{a=[a, a], b=[b], c=[c]}\n{a=97, b=98, c=99}\n[(a, X), (b, Y)]\n[aX, bY]\n1, 2, 3\nA, B\n[2, 4294967295]\n2, 4294967295\n97, 30028\n[1, 2]\n[a, b]\n[1, 2, 3]\n", mode: .jvmClass, root: root)
        }
    }
    @Test
    func m20InlineControlFlowSuspensionAndCapture() throws {
        try withWorkspace { root in
            try runM11(#"""
            import kotlin.coroutines.*
            class Gate {
                var pending: Continuation<Int>? = null
                suspend fun await(): Int = suspendCoroutine { pending = it }
                fun release(value: Int) { pending!!.resume(value) }
            }
            class Sink: Continuation<Map<Int, String>> {
                override val context: CoroutineContext get() = EmptyCoroutineContext
                override fun resumeWith(result: Result<Map<Int, String>>) { println(result.getOrThrow()) }
            }
            suspend fun work(gate: Gate): Map<Int, String> = listOf("a", "b").associate { gate.await() to it }
            fun early(): Int { try { listOf(1, 2, 3).groupBy { if (it == 2) return 42; it }; return 0 } finally { println("finally") } }
            fun terminal(): Int { sequenceOf(1, 2, 3).forEach { if (it == 2) return 43 }; return 0 }
            fun arrayEarly(): Int { intArrayOf(1, 2).associate { if (it == 2) return 44; it to it }; return 0 }
            fun main() {
                println(early()); println(terminal()); println(arrayEarly())
                val gate = Gate(); val job: suspend () -> Map<Int, String> = { work(gate) }
                job.startCoroutine(Sink()); println("pause1"); gate.release(7); println("pause2"); gate.release(8)
                var total = 0; val captured = sequenceOf(1, 2).map { total += it; total }
                println(total); println(captured.toList()); println(captured.toList()); println(total)
                val selector: (String) -> Int = { it.length }; println(listOf("a", "bb").groupBy(selector))
            }
            """#, expected: "finally\n42\n43\n44\npause1\npause2\n{7=a, 8=b}\n0\n[1, 3]\n[4, 6]\n6\n{1=[a], 2=[bb]}\n", mode: .jvmClass, root: root)
        }
    }

    @Test(arguments: [
        #"fun f(): Int { sequenceOf(1).map { return 1 }; return 0 }"#,
        #"fun f(): Int { listOf(1).joinToString { return 1 }; return 0 }"#,
        #"fun f(): Int { sequenceOf(1).onEach { return 1 }; return 0 }"#,
        #"fun f(): Int { sequenceOf(1).sortedBy { return 1 }; return 0 }"#,
        #"fun main() { listOf(1).groupBy { missing } }"#,
        #"fun main() { listOf(1).zip(42) }"#,
        #"fun main() { val values: Set<String> = setOf(1) }"#,
        #"fun main() { val values: Map<String, Int> = mutableMapOf(1 to 2) }"#,
        #"fun main() { 1.to(other = 2) }"#,
        #"fun main() { "abc".joinToString() }"#,
        #"suspend fun await(): Int = 1; suspend fun work() { sequenceOf(1).map { await() } }"#,
        #"fun main() { listOf(1).associate { it } }"#,
        #"fun main() { listOf(1).joinToString(unknown = 1) }"#,
        #"fun main() { generateSequence<Int>("bad") { it } }"#,
        #"fun main() { sequenceOf(Any()).sorted() }"#,
        #"fun main() { val x: Sequence<Int>? = null; x.toList() }"#,
    ])
    func m20InvalidCollectionProgramsPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

    @Test
    func m20JavaAndOfficialKotlinCollectionConsumers() throws {
        try withWorkspace { root in
            let result = try compile(#"""
            package api
            fun pair(): Pair<String, Int> = "answer" to 42
            fun grouped(input: List<String>): Map<Int, List<String>> = input.groupBy { it.length }
            fun pipeline(input: List<Int>): Sequence<Int> = input.asSequence().map { it * 2 }.filter { it > 2 }
            inline fun <K, V> associate(input: List<String>, transform: (String) -> Pair<K, V>): Map<K, V> = input.associate(transform)
            inline fun terminal(input: Sequence<Int>, action: (Int) -> Unit) { input.forEach(action) }
            """#, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try #"""
            import api.*
            fun early(): Int { associate<Int, String>(listOf("x")) { return 42 }; return 0 }
            fun stop(): Int { terminal(sequenceOf(1, 2)) { if (it == 2) return 43 }; return 0 }
            fun main() {
                val (a, b) = pair(); println("$a:$b"); println(grouped(listOf("a", "bb", "c")))
                println(pipeline(listOf(1, 2, 3)).joinToString())
                println(associate(listOf("a", "bb")) { it.length to it.uppercase() }); println(early()); println(stop())
            }
            """#.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "ConsumerKt"]).stdout == "answer:42\n{1=[a, c], 2=[bb]}\n4, 6\n{1=A, 2=BB}\n42\n43\n")
            }
            try #"""
            import java.util.Arrays;
            public class JavaConsumer {
                public static void main(String[] args) {
                    kotlin.Pair<String, Integer> pair = api.HelloKt.pair();
                    System.out.println(pair.getFirst() + ":" + pair.getSecond());
                    System.out.println(api.HelloKt.grouped(Arrays.asList("a", "bb", "c")));
                    System.out.println(kotlin.sequences.SequencesKt.toList(api.HelloKt.pipeline(Arrays.asList(1, 2, 3))));
                }
            }
            """#.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "answer:42\n{1=[a, c], 2=[bb]}\n[4, 6]\n")
        }
    }

}
#endif
