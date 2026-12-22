#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func m21UserFunctionsShadowBuilderNames() throws {
        try withWorkspace { root in
            try runM4("""
            fun sequence(block: () -> Int): Int = block()
            fun iterator(block: () -> Int): Int = block()
            fun main() { println(sequence { 42 }); println(iterator { 43 }) }
            """, expected: "42\n43\n", mode: .jvmClass, root: root)
        }
    }

    @Test(arguments: [
        #"suspend fun work() {}; fun main() { sequence<Int> { work(); yield(1) } }"#,
        #"fun main() { sequence<Int> { val alias = this; alias.yield(1) } }"#,
        #"suspend fun plain(scope: kotlin.sequences.SequenceScope<Int>) { scope.yield(1) }"#,
        #"fun main() { sequence<Int> outer@ { yieldAll(sequence<Int> { this@outer.yield(1) }) } }"#,
        #"fun f(): Int { sequence<Int> { return 1 }; return 0 }"#,
        #"fun main() { sequence<Int> { sequenceOf(1).map { yield(it) }.toList() } }"#,
        #"fun main() { sequence<Int>(unknown = { yield(1) }) }"#,
        #"fun main() { iterator<Int>(unknown = { yield(1) }) }"#,
        #"fun main() { sequence<Int> { yield("wrong") } }"#,
        #"fun main() { sequence<Int> { yieldAll(arrayOf(1)) } }"#,
        #"fun main() { sequence<Int, String> { yield(1) } }"#,
        #"fun main() { sequence<Int>(null) }"#,
        #"fun main() { yield(1) }"#,
        #"abstract class Derived: kotlin.sequences.SequenceScope<Int>()"#,
        #"suspend fun work() {}; suspend fun <S: kotlin.sequences.SequenceScope<Int>> S.bad() { work() }"#,
        #"import kotlin.sequences.*; class Custom: SequenceScope<Int>() { override suspend fun yield(value: Int) {}; override suspend fun yieldAll(iterator: Iterator<Int>) {} }"#,
        #"fun main() { sequence<Int> { val nested: suspend () -> Unit = { yield(1) }; nested() } }"#,
        #"fun bad(scope: kotlin.sequences.SequenceScope<Int>) = sequence<Int> { scope.yield(1) }"#,
        #"fun bad(g: suspend (kotlin.sequences.SequenceScope<Int>) -> Unit) = sequence<Int> { g(this) }"#,
        #"fun bad(f: suspend kotlin.sequences.SequenceScope<Int>.() -> Unit) = sequence<Int> { val alias = this; alias.f() }"#,
        #"fun bad(f: suspend kotlin.sequences.SequenceScope<Int>.() -> Unit) = sequence<Int> { f.invoke(this) }"#,
    ])
    func m21InvalidBuildersPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

    @Test
    func m21JavaAndOfficialKotlinBuilderConsumers() throws {
        try withWorkspace { root in
            let result = try compile(#"""
            package api
            import kotlin.sequences.*
            fun values(n: Int): Sequence<Int> = sequence { for (i in 1..n) { yield(i); yieldAll(listOf(i * 10)) } }
            fun items(): Iterator<String> = iterator { yield("a"); yieldAll(sequenceOf("b", "c")) }
            suspend fun <T> SequenceScope<T>.twice(value: T) { yield(value); yield(value) }
            inline fun <reified T> selected(values: List<Any>): Sequence<T> = sequence { for (item in values) if (item is T) yield(item) }
            fun from(block: suspend SequenceScope<Int>.() -> Unit): Sequence<Int> = sequence(block)
            """#, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let jar = root.appendingPathComponent("hello.jar").path, runtime = try m11Runtime()
            try #"""
            import api.*
            fun main() {
                println(values(2).toList()); println(items().asSequence().joinToString())
                println(sequence { twice(7) }.toList()); println(from { yield(8); yieldAll(listOf(9)) }.toList())
                println(selected<String>(listOf(1, "x", 2, "y")).toList())
            }
            """#.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["consumer.kt", "-cp", jar + ":" + runtime, "-d", "consumer.jar"], root: root)
            for cp in [jar + ":" + runtime, runtime + ":" + jar] {
                #expect(try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + cp, "ConsumerKt"]).stdout == "[1, 10, 2, 20]\na, b, c\n[7, 7]\n[8, 9]\n[x, y]\n")
            }
            try #"""
            public class JavaConsumer {
                public static void main(String[] args) {
                    System.out.println(kotlin.sequences.SequencesKt.toList(api.HelloKt.values(2)));
                    java.util.Iterator<String> it = api.HelloKt.items();
                    while (it.hasNext()) System.out.println(it.next());
                }
            }
            """#.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar + ":" + runtime, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar + ":" + runtime, "JavaConsumer"]).stdout == "[1, 10, 2, 20]\na\nb\nc\n")
        }
    }

}
#endif
