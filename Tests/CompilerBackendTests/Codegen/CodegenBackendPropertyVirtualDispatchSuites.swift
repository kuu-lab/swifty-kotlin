#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendClassPropertyVirtualDispatchTests {

    @Test
    func testOverriddenBareDefaultAccessorsDispatchThroughGenericBase() throws {
        let source = try diffCaseSource("overridden_bare_property_accessors.kt")
            .replacingOccurrences(of: "    println(\"OK\")\n", with: "")
        try assertKotlinOutput(
            source,
            moduleName: "KUU3607BareDefaultAccessors",
            expected: "",
            optLevel: OptimizationLevel.O0,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }
}

@Suite
struct CodegenBackendInterfacePropertyDispatchTests {

    @Test
    func testSourceStdlibTopLevelExtensionsKeepCharSequenceLengthItableSlot() throws {
        let source = """
        fun lengthOf(value: CharSequence): Int = value.length
        fun main() { println(lengthOf("ab")) }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CharSequenceLengthSourceStdlibItable",
            expected: "2\n",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testInterfacePropertySetterDispatchAcrossKlibBoundary() throws {
        let librarySource = """
        package fixture

        interface Counter {
            val name: String
            var value: Int
        }

        class First(override val name: String, override var value: Int) : Counter
        class Second(override val name: String, override var value: Int) : Counter
        """
        let consumerSource = """
        package consumer

        import fixture.Counter
        import fixture.First
        import fixture.Second

        fun incrementTwice(counter: Counter) {
            counter.value = counter.value + 1
            counter.value = counter.value + 1
        }

        fun main() {
            val first: Counter = First("first", 1)
            val second: Counter = Second("second", 2)
            repeat(3) {
                incrementTwice(first)
                incrementTwice(second)
            }
            first.value = 7
            second.value = 8
            println("${first.name}:${first.value}")
            println("${second.name}:${second.value}")
        }
        """

        try withCompiledLibrary(source: librarySource, moduleName: "InterfaceSetterLibrary") { libraryPath in
            try withTemporaryFile(contents: consumerSource) { consumerPath in
                let outputBase = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: outputBase) }

                let consumer = try makeArtifactCompilationContext(
                    inputs: [consumerPath],
                    moduleName: "InterfaceSetterConsumer",
                    emit: .executable,
                    outputPath: outputBase,
                    searchPaths: [libraryPath]
                )
                try runToLowering(consumer)
                try assertNoDiagnosticErrors(consumer)
                try CodegenPhase().run(consumer)
                try LinkPhase().run(consumer)

                let result = try CommandRunner.run(executable: outputBase, arguments: [])
                #expect(result.exitCode == 0)
                #expect(result.stdout == "first:7\nsecond:8\n")
            }
        }
    }
}
#endif
