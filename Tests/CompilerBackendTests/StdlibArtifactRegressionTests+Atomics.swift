@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testAtomicReferenceGenericThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import kotlin.concurrent.AtomicReference

        fun main() {
            val reference = AtomicReference("source-plus-residual")
            val loaded: String = reference.get()
            println(loaded)
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "AtomicReferenceArtifact",
            expected: "source-plus-residual\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testBundledAtomicPropertySetterSharedPath() throws {
        let artifactPath = try Self.buildStdlibArtifact()

        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        import kotlin.native.concurrent.AtomicInt
        import kotlin.native.concurrent.AtomicLong
        fun main() {
            val i = AtomicInt(1)
            i.value = 42
            println(i.value)
            val l = AtomicLong(10)
            l.value = 64
            println(l.value)
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "AtomicPropertySetterArtifact",
            expected: "42\n64\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testLegacyAtomicIntMethodsResolveThroughPrecompiledStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        import kotlin.native.concurrent.AtomicInt

        fun main() {
            val atomic = AtomicInt(10)
            println(atomic.compareAndSwap(10, 20))
            println(atomic.getAndAdd(3))
            println(atomic.getAndIncrement())
            println(atomic.getAndDecrement())
            atomic.increment()
            atomic.decrement()
            println(atomic.value)
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "LegacyAtomicIntMethodsArtifact",
            expected: "10\n20\n23\n24\n23\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test(arguments: [false, true])
    func testBundledAtomicExtensionPropertyCompoundAssign(fromSource: Bool) throws {
        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let source = """
        @file:Suppress("DEPRECATION_ERROR")
        import kotlin.native.concurrent.AtomicInt
        fun main() {
            val i = AtomicInt(10)
            i.value += 5
            println(i.value)
            println(i.value++)
            println(++i.value)
            println(i.value--)
            println(--i.value)
            i.value -= 3
            i.value *= 2
            i.value /= 4
            i.value %= 4
            println(i.value)
        }
        """
        try assertKotlinExecutableOutput(
            source,
            moduleName: "AtomicPropertyCompoundAssign",
            expected: "15\n15\n17\n17\n15\n2\n",
            includeStdlib: fromSource,
            stdlibLibraryPath: artifactPath
        )
    }
}
