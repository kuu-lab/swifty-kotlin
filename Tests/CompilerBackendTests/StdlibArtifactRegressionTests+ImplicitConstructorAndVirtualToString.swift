@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testImplicitNoArgConstructorLinksWithSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        class P
        fun main() { P(); println("ok") }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU3020ImplicitConstructorArtifact",
            expected: "ok\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}

extension StdlibArtifactRegressionTests {

    @Test
    func testAbstractReceiverToStringVirtualCallUsesUniformRawSlotABI() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        sealed class Base
        class ImplA(val v: Int) : Base() {
            override fun toString() = "A$v"
        }
        class ImplNoOverride(val v: Int) : Base()

        abstract class Abs
        class ImplD(val v: Int) : Abs() {
            override fun toString() = "D$v"
        }

        abstract class A3
        data class DC(val v: Int) : A3()

        open class WithToString {
            override fun toString() = "W"
        }
        data class DC2(val v: Int) : WithToString()

        fun main() {
            val a: Base = ImplA(1)
            println(a.toString())
            val b: Base = ImplNoOverride(2)
            println(b.toString().startsWith("ImplNoOverride@"))
            val d: Abs = ImplD(3)
            println(d.toString())
            val x: A3 = DC(9)
            println(x.toString())
            val y: WithToString = DC2(8)
            println(y.toString())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU4487AbstractReceiverToStringArtifact",
            expected: "A1\ntrue\nD3\nDC(v=9)\nDC2(v=8)\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}
