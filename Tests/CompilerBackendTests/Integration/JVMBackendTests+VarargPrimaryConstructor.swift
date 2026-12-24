#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func primitiveVarargPrimaryConstructorMatchesKotlinc() throws {
        try withWorkspace { root in
            let source = """
            class Box(vararg val elements: Int)
            class FixedBox(val elements: IntArray)
            fun main() {
                val empty = Box()
                println(empty.elements.size)
                val emptySpread = Box(*intArrayOf())
                println(emptySpread.elements.size)
                val one = Box(9)
                println(one.elements.size)
                println(one.elements[0])
                val many = Box(1, 2, 3)
                println(many.elements.size)
                println(many.elements[0])
                println(many.elements[2])
                val input = intArrayOf(4, 5)
                val spread = Box(*input)
                input[0] = 40
                println(spread.elements.size)
                println(spread.elements[0])
                println(spread.elements[1])
                val mixed = Box(6, *intArrayOf(7, 8))
                println(mixed.elements.size)
                println(mixed.elements[0])
                println(mixed.elements[2])
                println(FixedBox(intArrayOf(2, 3)).elements.size)
            }
            """
            let result = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let appJar = root.appendingPathComponent("hello.jar")
            let candidate = try java(["-jar", appJar.path])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(candidate.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stderr.isEmpty)
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stdout == "0\n0\n1\n9\n3\n1\n3\n2\n4\n5\n3\n6\n8\n2\n")

            let varargSignature = try javap(["-p", "-s", "-classpath", appJar.path, "Box"])
            #expect(varargSignature.stdout.contains("public Box(int...);"))
            #expect(varargSignature.stdout.contains("descriptor: ([I)V"))
            #expect(varargSignature.stdout.contains("descriptor: ()[I"))
            let arrayControlSignature = try javap(["-p", "-s", "-classpath", appJar.path, "FixedBox"])
            #expect(arrayControlSignature.stdout.contains("public FixedBox(int[]);"))
        }
    }

    @Test
    func privateVarargPropertyPrimaryConstructorMatchesKotlinc() throws {
        try withWorkspace { root in
            let source = """
            class Button
            class TextInputLayout
            class NonEmptyValidator(private val actionButton: Button, private vararg val textInputs: TextInputLayout) {
                val count: Int get() = textInputs.size
            }
            fun main() {
                println(NonEmptyValidator(Button(), TextInputLayout()).count)
                println(NonEmptyValidator(Button(), TextInputLayout(), TextInputLayout()).count)
                println(NonEmptyValidator(Button()).count)
            }
            """
            let result = try compile(source, root: root, mode: .jvmJar, includeJVMRuntime: true)
            try #require(result.0 == 0, "\(result.1.map(\.message))")

            let appJar = root.appendingPathComponent("hello.jar")
            let candidate = try java(["-jar", appJar.path])
            #expect(candidate.exitCode == 0, "\(candidate.stderr)")
            #expect(candidate.stderr.isEmpty)

            let referenceBuild = try jvmTool("kotlinc", ["hello.kt", "-include-runtime", "-d", "reference.jar"], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let reference = try java(["-jar", root.appendingPathComponent("reference.jar").path])
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stderr.isEmpty)
            #expect(candidate.stdout == reference.stdout)
            #expect(candidate.stdout == "1\n2\n0\n")

            let signature = try javap(["-p", "-s", "-classpath", appJar.path, "NonEmptyValidator"])
            #expect(signature.stdout.contains("public NonEmptyValidator(Button, TextInputLayout...);"))
            #expect(signature.stdout.contains("descriptor: (LButton;[LTextInputLayout;)V"))
        }
    }

    @Test
    func omittedVarargDefaultsUseDefaultBridgeRatherThanEmptyArray() throws {
        try withWorkspace { root in
            try runM11("""
            object DefaultVarargSource {
                val ints = intArrayOf(4, 5)
                val words = arrayOf("a", "b")
                var calls = 0
                fun next(): IntArray { calls++; return ints }
            }
            enum class DefaultIntVararg(val label: String, vararg val values: Int = DefaultVarargSource.next()) {
                FIRST("first"), SECOND("second"), EMPTY("empty", *intArrayOf()),
                NAMED("named", values = DefaultVarargSource.ints), EXPLICIT("explicit", 6, 7)
            }
            enum class DefaultRefVararg(vararg val values: String = DefaultVarargSource.words) {
                FIRST, SECOND, EMPTY(*emptyArray()), EXPLICIT("x"),
                NAMED(values = DefaultVarargSource.words)
            }
            fun direct(base: Int, vararg values: Int = intArrayOf(base)): IntArray = values
            class Holder(val base: Int, vararg val values: Int = intArrayOf(base))
            fun main() {
                println(DefaultIntVararg.FIRST.values.joinToString())
                println(DefaultIntVararg.FIRST.values === DefaultVarargSource.ints)
                println(DefaultIntVararg.FIRST.values === DefaultIntVararg.SECOND.values)
                println(DefaultIntVararg.EMPTY.values.size)
                println(DefaultIntVararg.NAMED.values === DefaultVarargSource.ints)
                println(DefaultIntVararg.EXPLICIT.values.joinToString())
                println(DefaultVarargSource.calls)
                DefaultVarargSource.ints[0] = 9
                println(DefaultIntVararg.SECOND.values.joinToString())
                println(DefaultIntVararg.NAMED.values.joinToString())
                println(DefaultRefVararg.FIRST.values === DefaultVarargSource.words)
                println(DefaultRefVararg.FIRST.values === DefaultRefVararg.SECOND.values)
                println(DefaultRefVararg.EMPTY.values.size)
                println(DefaultRefVararg.EXPLICIT.values.joinToString())
                println(DefaultRefVararg.NAMED.values === DefaultVarargSource.words)
                println(direct(42).joinToString())
                println(direct(42, *intArrayOf()).size)
                println(direct(42, 1, 2).joinToString())
                println(Holder(3).values.joinToString())
                println(Holder(3, *intArrayOf()).values.size)
                fun local(base: Int, vararg values: Int = intArrayOf(base)): IntArray = values
                println(local(8).joinToString())
                println(local(8, *intArrayOf()).size)
            }
            """, expected: """
            4, 5
            true
            true
            0
            false
            6, 7
            2
            9, 5
            4, 5
            true
            true
            0
            x
            false
            42
            0
            1, 2
            3
            0
            8
            0

            """, mode: .jvmClass, root: root)
        }
    }
}
#endif
