@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing
import TestStdlibCache

extension StdlibArtifactRegressionTests {
    @Test(arguments: [false, true])
    func testAnonymousObjectCanInheritOpenLocalClass(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        let artifactPath: String?
        if useArtifact {
            artifactPath = try Self.buildStdlibArtifact()
        } else {
            TestStdlibCache.shared.prepare()
            guard CompilerOptions.defaultStdlibLibraryPath != nil else {
                throw CompilerPipelineError.invalidInput("Expected the default stdlib cache to publish an artifact")
            }
            artifactPath = nil
        }
        let source = """
        class A {
            var a: String = "Fail"

            init {
                open class B() {
                    open fun s(): String = "O"
                }

                val o = object : B() {
                    override fun s(): String = "K"
                }
                a = B().s() + o.s()
            }
        }

        fun original(): String = A().a

        fun minimum(): String {
            open class B {
                open fun s(): String = "O"
            }
            val x = object : B() {
                override fun s(): String = "K"
            }
            return x.s()
        }

        fun namedLocalControl(): String {
            open class B {
                open fun s(): String = "O"
            }
            class C : B() {
                override fun s(): String = "K"
            }
            return C().s()
        }

        open class TopLevelBase {
            open fun s(): String = "O"
        }

        fun topLevelAnonymousControl(): String {
            val x = object : TopLevelBase() {
                override fun s(): String = "K"
            }
            return x.s()
        }

        fun main() {
            println(original())
            println(minimum())
            println(namedLocalControl())
            println(topLevelAnonymousControl())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "LocalOpenClassAnonymousObject",
            expected: "OK\nK\nK\nK\n",
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: !useArtifact,
            requireNoDiagnosticErrors: true,
            timeout: 10
        )
    }
}
