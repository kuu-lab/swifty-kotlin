@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct InheritedGenericPropertyReferenceArtifactTests {
    @Test(arguments: [false, true])
    func inheritedPropertyReferenceReturnType(separateLibrary: Bool) throws {
        let source = try diffCaseSource("kuu_3813_inherited_generic_property_return_type.kt")
        let expected = "A?\nU?\nA?\nT?\nA\nH<T>\nA?\n"

        guard separateLibrary else {
            try compileAndRunKotlin(
                source,
                expectedOutput: expected,
                moduleName: "InheritedGenericPropertySource",
                allowDefaultStdlibLibrary: false
            )
            return
        }

        let main = try #require(source.range(of: "fun main()"))
        try withCompiledLibrary(
            source: String(source[..<main.lowerBound]),
            moduleName: "InheritedGenericPropertyAPI"
        ) { library in
            try withTemporaryFile(contents: String(source[main.lowerBound...])) { input in
                let output = input + ".out"
                defer { try? FileManager.default.removeItem(atPath: output) }
                try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                    moduleName: "InheritedGenericPropertyConsumer",
                    inputs: [input],
                    outputPath: output,
                    emit: .executable,
                    searchPaths: [library],
                    target: defaultTargetTriple(),
                    stdlibLibraryPath: try testStdlibArtifactPath()
                )))
                let run = try CommandRunner.run(executable: output, arguments: [])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == expected)
            }
        }
    }
}
