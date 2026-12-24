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
    func m9HiddenConstructorSlotsAreIncludedInLimits() throws {
        let parameters = (0..<254).map { "p\($0): Int" }.joined(separator: ", ")
        try assertJVMDiagnostics("class Outer { inner class Inner(\(parameters)) }; fun main() {}", messageContains: "slot limit", expectedExitCode: 1, outputShouldBeAbsent: true)
    }

}
#endif
