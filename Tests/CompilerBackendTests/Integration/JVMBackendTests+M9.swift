#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {


    @Test
    func m9DataObjectsAndDataConstructorDefaults() throws {
        try withWorkspace { root in
            try runM4("""
            package demo
            open class Named { final override fun toString(): String = "inherited" }
            data object Child: Named()
            sealed interface Result
            data object Empty: Result
            class Container { data object Nested }
            data object Custom { override fun toString(): String = "custom" }
            data class Point(val x: Int = 21, val label: String = "answer")
            fun main() {
                println(Empty); println(Container.Nested); println(Custom); println(Child)
                println(Empty == Empty)
                println(Empty.hashCode())
                println(Container.Nested.hashCode())
                println(Point()); println(Point(label = "named").copy(x = 42))
            }
            """, expected: "Empty\nNested\ncustom\ninherited\ntrue\n1759660386\n2065108975\nPoint(x=21, label=answer)\nPoint(x=42, label=named)\n", mode: .jvmClass, root: root, mainClass: "demo.HelloKt")
        }
    }



    @Test
    func m9SuspendDefaultCallsUseContinuationBeforeMasks() throws {
        try withWorkspace { root in
            try runM7Coroutine("""
            import kotlin.coroutines.*
            interface Value { suspend fun result(n: Int = 21): Int }
            class Impl: Value { override suspend fun result(n: Int): Int = n * 2 }
            suspend fun suspended(a: Int = 20, b: Int = a + 2): Int = suspendCoroutine<Int> { it.resume(a + b) }
            suspend fun Int.add(n: Int = 2): Int = suspended(a = this, b = n)
            suspend fun main() {
                println(suspended()); println(suspended(b = 22)); println(40.add())
                val v: Value = Impl(); println(v.result())
            }
            """, expected: "42\n42\n42\n42\n", mode: .jvmClass, root: root)
        }
    }

    @Test(arguments: [
        "fun value(a: Int = 1): Int = a; fun main() { value(missing = 2) }",
        "fun value(a: Int = 1): Int = a; fun main() { value(a = 1, a = 2) }",
        "class Outer { inner class Inner }; fun main() { Outer.Inner() }",
        "data object Bad { override fun hashCode(): Int = 1 }; fun main() {}",
        "fun make() = object { val value = 42 }; fun main() { println(make().value) }",
        "interface A; interface B; fun make() = object: A, B {}; fun main() {}",
    ])
    func m9InvalidArgumentsAndNominalsPreserveOutput(source: String) throws {
        try assertJVMDiagnostics(source, expectedExitCode: 1, forbidICE: true, preserveExistingOutput: true, mode: .jvmJar)
    }

    @Test
    func m9NamedArrayAndHigherOrderArguments() throws {
        try withWorkspace { root in
            try runM11("""
            fun mark(n: Int): Int { println(n); return n }
            fun initializer(): (Int) -> Int { println("init"); return { it + 1 } }
            fun operation(): (Int, Int) -> Int { println("operation"); return { a, b -> a + b } }
            fun main() {
                val values = IntArray(init = initializer(), size = mark(3))
                println(message = values.fold(operation = operation(), initial = mark(10)))
                println(values.map(transform = { it * 2 })[2])
            }
            """, expected: "init\n3\noperation\n10\n16\n6\n", mode: .jvmClass, root: root)
        }
    }

    @Test
    func m9HiddenConstructorSlotsAreIncludedInLimits() throws {
        let parameters = (0..<254).map { "p\($0): Int" }.joined(separator: ", ")
        try assertJVMDiagnostics("class Outer { inner class Inner(\(parameters)) }; fun main() {}", messageContains: "slot limit", expectedExitCode: 1, outputShouldBeAbsent: true)
    }

}
#endif
