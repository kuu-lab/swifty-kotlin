@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testJavaClassDeclaredConstructorsAcrossStdlibSurfaces() throws {
        let source = """
        class A { inner class B }

        fun box(): String {
            val constructors: Array<java.lang.reflect.Constructor<*>> =
                A.B::class.java.getDeclaredConstructors()
            return if (constructors.size == 1) "OK" else "FAIL"
        }

        fun control(): String {
            A.B::class.java.desiredAssertionStatus()
            return "OK"
        }

        fun main() {
            println(box())
            println(control())
        }
        """
        let artifact = try Self.buildStdlibArtifact()
        let lanes: [(library: String?, level: OptimizationLevel)] = [
            (nil, .O0),
            (artifact, .O0),
            (artifact, .O2),
        ]
        for (library, level) in lanes {
            try assertKotlinExecutableOutput(
                source,
                moduleName: "JavaClassDeclaredConstructors",
                expected: "OK\nOK\n",
                expectEmptyStderr: true,
                optLevel: level,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }
    }
}
