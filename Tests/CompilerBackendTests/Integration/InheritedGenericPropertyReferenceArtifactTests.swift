@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct InheritedGenericPropertyReferenceArtifactTests {
    private let declarations = """
    interface H<T> { val parent: T? }
    interface A : H<A>
    interface B<U> : H<U>
    interface C : B<A>
    class Impl : A { override val parent: A? get() = null }
    """

    @Test(arguments: [false, true])
    func inheritedPropertyReferenceReturnType(separateLibrary: Bool) throws {
        let sourceTypeParameterChecks = separateLibrary ? "" : """
            verify(B<Int>::parent.returnType.toString(), "U?")
            verify(H<A>::parent.returnType.toString(), "T?")
        """
        let consumer = """
        fun verify(actual: String, expected: String) {
            val divisor = if (actual == expected) 1 else 0
            1 / divisor
        }

        fun main() {
            verify(A::parent.returnType.toString(), "A?")
            verify(C::parent.returnType.toString(), "A?")
            val a: A = Impl()
            verify(a::parent.returnType.toString(), "A?")
        \(sourceTypeParameterChecks)
        }
        """

        guard separateLibrary else {
            try assertKotlinOutput(
                declarations + "\n" + consumer,
                moduleName: "InheritedGenericPropertySource",
                expected: "",
                includeStdlib: false
            )
            return
        }

        try withTemporaryFiles(contents: [declarations, consumer]) { inputs in
            let libraryBase = inputs[0] + ".api"
            let library = libraryBase + ".kklib"
            let output = inputs[1] + ".out"
            defer {
                try? FileManager.default.removeItem(atPath: library)
                try? FileManager.default.removeItem(atPath: output)
            }
            let driver = makeTestDriver()
            try assertCompilationSucceeded(driver.runForTesting(options: CompilerOptions(
                moduleName: "InheritedGenericPropertyAPI",
                inputs: [inputs[0]],
                outputPath: libraryBase,
                emit: .library,
                target: .hostDefault(),
                includeStdlib: false
            )))
            try assertCompilationSucceeded(driver.runForTesting(options: CompilerOptions(
                moduleName: "InheritedGenericPropertyConsumer",
                inputs: [inputs[1]],
                outputPath: output,
                emit: .executable,
                searchPaths: [library],
                target: .hostDefault(),
                includeStdlib: false
            )))
            let run = try CommandRunner.run(executable: output, arguments: [], timeout: 10)
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout.isEmpty)
        }
    }
}
