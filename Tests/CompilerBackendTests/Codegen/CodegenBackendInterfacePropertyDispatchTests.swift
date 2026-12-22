#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendInterfacePropertyDispatchTests {

    @Test
    func testInterfacePropertyAssignmentInsideSuspendReceiverLambda() throws {
        let source = try diffCaseSource("kuu_3301_interface_default_suspend_receiver_assignment.kt")

        try assertKotlinOutput(
            source,
            moduleName: "Kuu3301InterfaceDefaultSuspendReceiverAssignment",
            expected: "OK\nGeneric OK\n"
        )
    }

    @Test
    func testBug211CharSequenceLengthDispatchAcrossImplementations() throws {
        let source = """
        fun lengthOf(value: CharSequence): Int = value.length
        fun CharSequence.lengthViaExtension(): Int = this.length

        class CustomSequence(private val content: String) : CharSequence {
            override val length: Int
                get() = content.length
            override fun get(index: Int): Char = content[index]
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
                content.substring(startIndex, endIndex)
        }

        fun main() {
            println(lengthOf("hello"))
            println("world".lengthViaExtension())
            println(StringBuilder("xyz").lengthViaExtension())
            println(lengthOf(CustomSequence("custom")))
            println(CustomSequence("custom").lengthViaExtension())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "Bug211CharSequenceLengthDispatch",
            expected: "5\n5\n3\n6\n6\n"
        )
    }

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
    func testKsp817CharSequenceGetDispatchAcrossImplementations() throws {
        let source = """
        fun getAt(value: CharSequence, index: Int): Char = value[index]

        class CustomSequence(private val content: String) : CharSequence {
            override val length: Int
                get() = content.length
            override fun get(index: Int): Char = content[index]
            override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
                content.substring(startIndex, endIndex)
        }

        fun main() {
            println(getAt("hello", 1))
            println(getAt(StringBuilder("xyz"), 2))
            println(getAt(CustomSequence("custom"), 3))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "Ksp817CharSequenceGetDispatch",
            expected: "e\nz\nt\n"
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
