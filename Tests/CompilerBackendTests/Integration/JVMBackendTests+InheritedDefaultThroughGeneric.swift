#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func inheritedGenericDefaultReferenceAdaptersBoxArguments(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("inheritedGenericDefaultReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("inheritedGenericDefaultReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "inheritedGenericDefaultReferenceAdapters", mode: mode)
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func inheritedOnlyGenericDefaultReferenceAdaptersKeepDefaultOwner(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("inheritedOnlyGenericDefaultReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("inheritedOnlyGenericDefaultReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: mode, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "inheritedOnlyGenericDefaultReferenceAdapters", mode: mode)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func inheritedMethodGenericBoundBridges(mode: EmitMode) throws {
        try assertJVM("""
        interface Echo<A> { fun <T : A> echo(value: T): T }
        open class Base<B> { open fun <T : B> echo(value: T): T = value }
        class Implementation : Base<Number>(), Echo<Number>
        class Forward(base: Echo<Number>) : Echo<Number> by base
        class Explicit : Base<Number>(), Echo<Number> {
            override fun <T : Number> echo(value: T): T = value
        }
        interface Mapper<T> { fun map(value: T): String }
        class IntMapper : Mapper<Int> { override fun map(value: Int): String = "int:" + value }
        interface Covariant { fun value(index: Int): Any }
        class Narrow : Covariant { override fun value(index: Int): String = "narrow:" + index }
        fun main() {
            val direct = Implementation()
            println(direct.echo(7))
            val inherited: Echo<Number> = direct
            println(inherited.echo(9))
            val forwarded: Echo<Number> = Forward(direct)
            println(forwarded.echo(11))
            val explicit: Echo<Number> = Explicit()
            println(explicit.echo(13))
            val mapper: Mapper<Int> = IntMapper()
            println(mapper.map(17))
            val covariant: Covariant = Narrow()
            println(covariant.value(19))
        }
        """, "7\n9\n11\n13\nint:17\nnarrow:19\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func inheritedGenericDefaultsBoxPrimitiveArguments(mode: EmitMode) throws {
        try assertJVMOutput(
            """
        interface Api<T> { fun number(input: T, suffix: String = "!"): String }
        open class IntBase { fun number(input: Int, suffix: String): String = "$input$suffix" }
        class IntLeaf: IntBase(), Api<Int> { fun implicit(): String = number(12) }
        open class LongBase { fun number(input: Long, suffix: String): String = "$input$suffix" }
        class LongLeaf: LongBase(), Api<Long>
        open class DoubleBase { fun number(input: Double, suffix: String): String = "$input$suffix" }
        class DoubleLeaf: DoubleBase(), Api<Double>
        fun main() {
            val leaf = IntLeaf()
            println(leaf.number(9))
            println(leaf.number(input = 10))
            println(leaf.number(11, "?"))
            println(leaf.implicit())
            val api: Api<Int> = leaf
            println(api.number(13))
            val present: IntLeaf? = leaf
            val absent: IntLeaf? = null
            println(present?.number(14))
            println(absent?.number(15))
            println(LongLeaf().number(21L))
            println(DoubleLeaf().number(1.5))
        }
        """,
            expected: "9!\n10!\n11?\n12!\n13!\n14!\nnull\n21!\n1.5!\n",
            mode: mode,
            useJarLauncher: false
        )
    }
}
#endif
