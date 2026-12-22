#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func collectionHigherOrderOperationsAndArrayInitializers() throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                var total = 0
                val mapped = listOf(1, 2, 3).map { it * 2 }.filter { it > 2 }
                mapped.forEach { value -> if (value == 4) return@forEach; total += value }
                println(total)
                println(mapped.fold(10) { sum, value -> sum + value })
                val values = IntArray(3) { index -> index + 1 }
                println(values.fold(0) { sum, value -> sum + value })
                val words = Array<String>(2) { index -> if (index == 0) "first" else "second" }
                words.forEach { println(it) }
                val emit: (String) -> Unit = { println(it) }
                words.forEach(emit)
                val action: () -> Unit = { println("unit") }
                action()
                val square: (Int) -> Int = { it * it }
                val squared = values.map(square)
                println(squared[2])
            }
            """, expected: "6\n20\n6\nfirst\nsecond\nfirst\nsecond\nunit\n9\n", mode: .jvmClass, root: root)
        }
    }
    @Test
    func functionTypesAndExtensionsAreCallableFromJavaAndOfficialKotlin() throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            fun apply(value: Int, operation: (Int) -> Int): Int = operation(value)
            fun counter(start: Int): () -> Int { var n = start; return { n += 1; n } }
            fun Int.plusOffset(other: Int): Int = this + other
            fun Int.withOperation(block: Int.() -> Int): Int = block()
            fun <T> T.pipe(block: (T) -> T): T = block(this)
            fun consume(action: (Int) -> Unit) { action(7) }
            fun action(): () -> Unit = { println("unit") }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            let jar = root.appendingPathComponent("hello.jar").path
            try """
            import kotlin.Unit;
            import kotlin.jvm.functions.Function0;
            import kotlin.jvm.functions.Function1;
            public class JavaConsumer {
                public static void main(String[] args) {
                    Function1<Integer, Integer> triple = x -> x * 3;
                    System.out.println(api.HelloKt.apply(14, triple));
                    Function0<Integer> next = api.HelloKt.counter(8);
                    System.out.println(next.invoke());
                    System.out.println(next.invoke());
                    System.out.println(api.HelloKt.plusOffset(20, 22));
                    System.out.println(api.HelloKt.withOperation(21, x -> x * 2));
                    System.out.println(api.HelloKt.pipe(21, triple));
                    api.HelloKt.consume(x -> { System.out.println(x); return Unit.INSTANCE; });
                    if (api.HelloKt.action().invoke() != Unit.INSTANCE) throw new AssertionError();
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", jar, "JavaConsumer.java"], root: root)
            #expect(try java(["-cp", root.path + ":" + jar, "JavaConsumer"]).stdout == "42\n9\n10\n42\n42\n63\n7\nunit\n")
            try """
            import api.*
            fun main() {
                println(apply(operation = { it * 3 }, value = 14))
                val next: () -> Int = counter(8)
                println(next())
                println(next())
                println(20.plusOffset(other = 22))
                println(21.withOperation { this * 2 })
                println(21.pipe { it * 3 })
                consume { println(it) }
                val callback: () -> Unit = action()
                println(callback() == Unit)
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Consumer.kt", "-cp", jar, "-include-runtime", "-d", "consumer.jar"], root: root)
            let consumer = root.appendingPathComponent("consumer.jar").path
            for classpath in [consumer + ":" + jar, jar + ":" + consumer] {
                #expect(try java(["-cp", classpath, "ConsumerKt"]).stdout == "42\n9\n10\n42\n42\n63\n7\nunit\ntrue\n")
            }
        }
    }

    @Test
    func functionArityLimitIsCheckedBeforeOutput() throws {
        try withWorkspace { root in
            for arity in [22, 23] {
                let types = Array(repeating: "Int", count: arity).joined(separator: ", ")
                let parameters = (0..<arity).map { "p\($0)" }.joined(separator: ", ")
                let arguments = Array(repeating: "1", count: arity).joined(separator: ", ")
                let sum = (0..<arity).map { "p\($0)" }.joined(separator: " + ")
                let source = "fun main() { val f: (\(types)) -> Int = { \(parameters) -> \(sum) }; println(f(\(arguments))) }"
                let output = root.appendingPathComponent("hello.jar")
                try? FileManager.default.removeItem(at: output)
                let result = try compile(source, root: root, mode: .jvmJar)
                #expect(result.0 == (arity == 22 ? 0 : 1), "\(result.1.map(\.message))")
                if arity == 22, result.0 == 0 {
                    #expect(try java(["-jar", output.path]).stdout == "22\n")
                } else { #expect(!FileManager.default.fileExists(atPath: output.path)) }
            }
        }
    }

    @Test
    func unicodeCapturesKeepDistinctBindingsAndDeterministicJar() throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                val `é` = 20
                val `e\u{0301}` = 22
                val callback = { `é` + `e\u{0301}` }
                println(callback())
            }
            """
            let output = root.appendingPathComponent("hello.jar")
            #expect(try compile(source, root: root, mode: .jvmJar).0 == 0)
            let first = try Data(contentsOf: output)
            #expect(try compile(source, root: root, mode: .jvmJar).0 == 0)
            #expect(try Data(contentsOf: output) == first)
            #expect(try java(["-jar", output.path]).stdout == "42\n")
        }
    }

    @Test(arguments: [
        "fun main() { val f: (Int) -> Int = { x -> x }; println(f(\"bad\")) }",
        "fun main() { val f: (Int) -> Int = { x, y -> x + y }; println(f(1)) }",
        "fun main() { val n = 0; val f = { n += 1 }; f() }",
        "fun take(block: () -> Int): Int = block(); fun bad(): Int = take { return 1 }",
        "fun main() { mapOf(\"a\" to 1).forEach { key, value -> println(value) } }",
    ])
    func rejectsUnsupportedOrInvalidM6ProgramsWithoutReplacingOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }
}
#endif
