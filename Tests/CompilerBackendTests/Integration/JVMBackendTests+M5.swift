#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [JVMTarget.java8, .java9, .java17])
    func privateInterfaceMethodsExecuteWithoutBecomingPublic(target: JVMTarget) throws {
        try withWorkspace { root in
            let source = """
            interface Counter {
                private fun step(value: Int): Int = value + 1
                fun count(): Int = step(2)
            }
            class CounterImpl : Counter
            fun main() { println(CounterImpl().count()) }
            """
            let result = try compile(source, root: root, mode: .jvmJar, jvmTarget: target)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let jarPath = root.appendingPathComponent("hello.jar").path
            let runtime = try m11Runtime()
            let generated = try java(["-cp", jarPath + ":" + runtime, "HelloKt"])

            try source.write(to: root.appendingPathComponent("Reference.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["Reference.kt", "-jvm-target", target.rawValue, "-include-runtime", "-d", "reference.jar"], root: root)
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(generated.stdout == "3\n")
            #expect(generated.stdout == reference.stdout)
            #expect(generated.stderr.isEmpty)

            let counter = try javap(["-classpath", jarPath, "-p", "-c", "-verbose", "Counter"])
            #expect(counter.stdout.contains("major version: \(target.classFileMajorVersion)"))
            #expect(counter.stdout.contains("private int step(int);"))
            let countMethod = counter.stdout
                .components(separatedBy: "public default int count();")
                .dropFirst()
                .first?
                .components(separatedBy: "public static int access$count$jd")
                .first ?? ""
            #expect(countMethod.contains("invokespecial"))
            #expect(countMethod.contains("InterfaceMethod step:(I)I"))
            #expect(!counter.stdout.contains("access$step"))

            let implementation = try javap(["-classpath", jarPath, "-p", "CounterImpl"])
            let defaults = try javap(["-classpath", jarPath, "-p", "Counter$DefaultImpls"])
            #expect(!implementation.stdout.contains("step("))
            #expect(defaults.stdout.contains("count(Counter)"))
            #expect(!defaults.stdout.contains("step("))
        }
    }
    @Test
    func genericArraysCollectionsAndExceptionsAreConsumableFromJavaAndKotlin() throws {
        try withWorkspace { root in
            let result = try compile("""
            package api
            class Box<T>(var value: T)
            interface Transform<T> { fun apply(value: T): T }
            class Increment: Transform<Int> { override fun apply(value: Int): Int = value + 1 }
            interface Named { fun name(): String }
            class Name: Named { override fun name(): String = "bound" }
            fun <T: Named> bounded(value: T): T = value
            fun <T> identity(value: T): T = value
            open class Base
            class Child: Base()
            fun count(items: List<Base>): Int = items.size
            fun sum(values: IntArray): Int { var result = 0; for (n in values) { result += n }; return result }
            fun first(values: Array<String>): String = values[0]
            fun numbers(): List<Int> = listOf(20, 22)
            fun failure(): Int { throw IllegalStateException("failure") }
            """, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            try """
            import api.*;
            import java.util.*;
            public class JavaConsumer {
                public static void main(String[] args) throws Exception {
                    Box<String> box = new Box<>("java");
                    System.out.println(box.getValue());
                    box.setValue("changed"); System.out.println(box.getValue());
                    Transform<Integer> t = new Increment(); System.out.println(t.apply(41));
                    System.out.println(HelloKt.identity(7) * 2);
                    System.out.println(HelloKt.bounded(new Name()).name());
                    System.out.println(HelloKt.count(Arrays.asList(new Child(), new Child())));
                    System.out.println(HelloKt.sum(new int[]{20,22}));
                    System.out.println(HelloKt.first(new String[]{"array"}));
                    System.out.println(HelloKt.numbers().get(1) + 20);
                    System.out.println(Box.class.getDeclaredField("value").getGenericType().getTypeName());
                    try { HelloKt.failure(); } catch(IllegalStateException e) { System.out.println(e.getMessage()); }
                }
            }
            """.write(to: root.appendingPathComponent("JavaConsumer.java"), atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["-cp", "hello.jar", "JavaConsumer.java"], root: root)
            let javaRun = try java(["-cp", root.path + ":" + root.appendingPathComponent("hello.jar").path + ":" + (try m11Runtime()), "JavaConsumer"])
            #expect(javaRun.stdout == "java\nchanged\n42\n14\nbound\n2\n42\narray\n42\nT\nfailure\n")
            try """
            import api.*
            fun main() {
                val box = Box<String>("kotlin")
                box.value = "changed"
                println(box.value)
                val transform: Transform<Int> = Increment()
                println(transform.apply(41))
                println(identity(7) * 2)
                println(bounded(Name()).name())
                println(count(listOf(Child(), Child())))
                println(sum(intArrayOf(20,22)))
                println(first(arrayOf("array")))
                val list: List<Int> = numbers()
                println(list[1] + 20)
                try { failure() } catch(e: IllegalStateException) { println(e.message) }
            }
            """.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["-cp", "hello.jar", "Consumer.kt", "-include-runtime", "-d", "consumer.jar"], root: root)
            let kotlinRun = try java(["-cp", root.appendingPathComponent("consumer.jar").path + ":" + root.appendingPathComponent("hello.jar").path, "ConsumerKt"])
            #expect(kotlinRun.stdout == "changed\n42\n14\nbound\n2\n42\narray\n42\nfailure\n")
            try "import api.*\nval invalid: String = identity(1)\n".write(to: root.appendingPathComponent("Invalid.kt"), atomically: true, encoding: .utf8)
            do {
                _ = try jvmTool("kotlinc", ["-cp", "hello.jar", "Invalid.kt", "-d", "invalid.jar"], root: root)
                Issue.record("Kotlin consumer accepted incompatible generic types.")
            } catch CommandRunnerError.nonZeroExit(let error) { #expect(error.exitCode != 0) }
        }
    }

    @Test
    func externalJavaArraySignaturesExecute() throws {
        try withWorkspace { root in
            let dependency = try javaFixture(root)
            let result = try compile("""
            import dep.Counter
            fun main() {
                println(Counter.array(intArrayOf(1, 2, 3)))
                val values = mutableListOf(1, 2, 3)
                println(values.remove(2))
                println(values.size)
                val set = mutableSetOf("a", "b")
                println(set.remove("a"))
                println(set.contains("b"))
            }
            """, root: root, mode: .jvmJar, classpath: [dependency.path])
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }
            #expect(try java(["-cp", root.appendingPathComponent("hello.jar").path + ":" + dependency.path + ":" + (try m11Runtime()), "HelloKt"]).stdout == "3\ntrue\n2\ntrue\ntrue\n")
        }
    }
    @Test(arguments: [
        "fun <reified T> identity(x: T): T = x",
        "fun <T> main() {}",
        "fun <T> make(): Array<T> = arrayOf<T>()",
        "fun main() { val a = arrayOf<Unit>() }",
        "fun unsupported(x: List<Unit>) {}",
        "fun main() { val a = intArrayOf(1); println(a[\"wrong\"]) }",
        "fun main() { val a = listOf(1); a[0] = 2 }",
        "fun main() { val a: MutableList<out Int> = mutableListOf(1); a[0] = 2 }",
        "fun main() { val a: Array<out Int> = arrayOf(1); a[0] = 2 }",
        "fun main() { val pair = Pair(1) }",
        "fun main() { try { throw 1 } catch(e: String) {} }",
        "fun main() { try { println(1) } }",
        "fun first(x: List<Int>): Int = 1; fun first(x: List<String>): Int = 2",
    ])
    func unsupportedOrInvalidM5PreservesExistingOutput(source: String) throws {
        try assertJVMDiagnostics(source, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

}
#endif
