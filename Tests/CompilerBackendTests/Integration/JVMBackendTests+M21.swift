#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {

    @Test
    func m21CaptureGenericHelpersAndReceiverFunctions() throws {
        try withWorkspace { root in
            try runM11(#"""
            import kotlin.sequences.*
            suspend fun <T> SequenceScope<T>.twice(value: T) { yield(value); this.yield(value) }
            inline fun action(block: () -> Unit) { block() }
            class Owner(val n: Int) {
                suspend fun SequenceScope<Int>.member() { twice(n); yield(n + 1) }
                fun values(): Sequence<Int> = sequence { member(); this.yield(this@Owner.n + 2) }
            }
            inline fun <reified T> selected(values: List<Any>): Sequence<T> = sequence { for (item in values) { if (item is T) yield(item) } }
            fun main() {
                println(Owner(3).values().toList())
                val f: suspend SequenceScope<Int>.() -> Unit = { yield(7) }
                println(sequence(block = f).toList()); println(iterator(block = f).asSequence().toList())
                println(sequence<Int> { f(); f(this); this.f() }.toList())
                var total = 10
                val shared = sequence { var local = 0; action { yield(total) }; listOf(1, 2).forEach { local += it; total++; yield(local + total) } }
                println(shared.toList()); println(shared.toList()); println(total)
                val left = shared.iterator(); val right = shared.iterator(); println(left.next()); println(right.next()); println(left.next()); println(right.next())
                println(selected<String>(listOf<Any>(1, "x", 2, "y")).toList())
                println(sequence<Long> { yield(4294967296L); yieldAll(listOf(9L)) }.toList())
                println(sequence<UInt> { yield(UInt.MAX_VALUE); yield(0u) }.toList())
                println(sequence<Char> { yield('界'); yieldAll("ab".asSequence()) }.joinToString())
            }
            """#, expected: "[3, 3, 4, 5]\n[7]\n[7]\n[7, 7, 7]\n[10, 12, 15]\n[12, 14, 17]\n14\n14\n14\n16\n17\n[x, y]\n[4294967296, 9]\n[4294967295, 0]\n界, a, b\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func m21RestrictedReceiverTypesAndFunctionValues() throws {
        try withWorkspace { root in
            try runM11(#"""
            import kotlin.sequences.*
            import kotlin.sequences.sequence
            import kotlin.sequences.iterator
            import kotlin.sequences.sequence as seq
            import kotlin.sequences.iterator as iter
            suspend fun <S: SequenceScope<Int>> S.genericYield() { yield(10) }
            suspend fun forward(f: suspend SequenceScope<Int>.() -> Unit, scope: SequenceScope<Int>) { f(scope) }
            suspend fun SequenceScope<Int>?.nullableSmart() { if (this != null) yield(2) }
            @JvmInline value class Id(val value: Int)
            fun main() {
                val f: suspend SequenceScope<Int>.() -> Unit = { yield(7) }
                val delegated: suspend SequenceScope<Int>.() -> Unit = { val alias = this; f(alias); this.f() }
                println(sequence(block = delegated).toList())
                println(sequence<Int> { nullableSmart(); genericYield() }.toList())
                val values = sequence { yieldAll(listOf(1, 2)); yieldAll(sequenceOf(3)) }; println(values.toList())
                println(iterator { yieldAll(listOf("x", "y")) }.asSequence().toList())
                println(seq { yieldAll(listOf(5, 6)) }.toList()); println(iter { yieldAll(listOf(7, 8)) }.asSequence().toList())
                println(kotlin.sequences.sequence { yieldAll(listOf(9)) }.toList()); println(kotlin.sequences.iterator { yieldAll(listOf(10)) }.asSequence().toList())
                println(sequence<Int> { buildString { yield(11); append("x") }; yield(12) }.toList())
                println(iter<Int> { yield(13); return@iter }.asSequence().toList())
                println(sequence<Id> { yield(Id(1)); yieldAll(listOf(Id(2))) }.map { it.value }.toList())
                println(sequence { yield(intArrayOf(3)); yieldAll(listOf(intArrayOf(4))) }.map { it[0] }.toList())
            }
            """#, expected: "[7, 7]\n[2, 10]\n[1, 2, 3]\n[x, y]\n[5, 6]\n[7, 8]\n[9]\n[10]\n[11, 12]\n[13]\n[1, 2]\n[3, 4]\n", mode: .jvmClass, root: root)
        }
    }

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
