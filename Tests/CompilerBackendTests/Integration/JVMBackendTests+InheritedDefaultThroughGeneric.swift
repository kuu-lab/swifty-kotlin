#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func inheritedGenericDefaultReferenceAdaptersBoxArguments() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("inheritedGenericDefaultReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("inheritedGenericDefaultReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: .jvmClass, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "inheritedGenericDefaultReferenceAdapters")
    }

    @Test
    func inheritedOnlyGenericDefaultReferenceAdaptersKeepDefaultOwner() throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("inheritedOnlyGenericDefaultReferenceAdapters.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("inheritedOnlyGenericDefaultReferenceAdapters.out"), encoding: .utf8)
        try withWorkspace { root in
            try runM11(source, expected: expected, mode: .jvmClass, root: root)
        }
        try repositoryStdlibRuntimeRegression(name: "inheritedOnlyGenericDefaultReferenceAdapters")
    }
}

extension JVMBackendTests {
    @Test
    func inheritedGenericDefaultsBoxPrimitiveArguments() throws {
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
            mode: .jvmClass,
            useJarLauncher: false
        )
    }
}
#endif
