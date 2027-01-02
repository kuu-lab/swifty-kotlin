import Foundation
@testable import CompilerBackend
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct GenericMethodDelegationArtifactTests {
    private var expectedOutput: String {
        "7\ninferred\n9\n11\nbound\nexplicit\ninterface\nsecond\n13\ntext:overload\ntext:interface overload\ngeneric\n18\n19\nshadow\nOK\n"
    }

    @Test(arguments: [0, 2])
    func sourcePreservesGenericCalls(optimization: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("generic.kt").path
        try repositoryFileSource("Scripts/diff_cases/class_delegation_generic_methods.kt", file: #filePath).write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("generic").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "GenericDelegation", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: nil, allowDefaultStdlibLibrary: false
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }

    @Test(arguments: [0, 2])
    func importedInterfacesAndExportedForwardersPreserveBinders(optimization: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let stdlib = try testStdlibArtifactPath()
        let source = try repositoryFileSource("Scripts/diff_cases/class_delegation_generic_methods.kt", file: #filePath)
        let main = try #require(source.range(of: "fun main() {"))
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("GenericAPI").path
        try ("package delegation.generics\n" + source[..<main.lowerBound])
            .write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "GenericAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let consumer = directory.appendingPathComponent("consumer.kt").path
        let extraDeclarations = """
        import delegation.generics.*
        class ImportedDelegate(base: Echo) : Echo by base
        class ImportedGeneric<C>(base: Child<C>) : Child<C> by base
        class ImportedGenericArgImpl : A<Int> {
            override fun foo(t: Int): String = if (t == 42) "OK" else "Fail $t"
        }
        """
        let extraCalls = """
            println(ImportedDelegate(EchoImpl()).echo(23))
            println(ImportedGeneric<CharSequence>(ChildImpl<CharSequence>()).choose<String>("imported"))
            println(Derived(ImportedGenericArgImpl()).foo(42))
        """
        let mainBody = String(source[main.lowerBound...])
        let closingBrace = try #require(mainBody.range(of: "}", options: .backwards))
        try (extraDeclarations + "\n" + mainBody[..<closingBrace.lowerBound] + extraCalls + "\n}\n")
            .write(toFile: consumer, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("consumer").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "GenericConsumer", inputs: [consumer], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput + "23\nimported\nOK\n")

        for receiver in ["GenericDelegate<CharSequence>(ChildImpl<CharSequence>())", "ImportedGeneric<CharSequence>(ChildImpl<CharSequence>())"] {
            let invalid = extraDeclarations + "\nfun main() { \(receiver).choose<Int>(7) }\n"
            let context = CompilerDriver().runFrontend(options: CompilerOptions(
                moduleName: "InvalidGenericConsumer", inputs: [consumer], outputPath: output, emit: .executable,
                searchPaths: [library + ".kklib"], target: defaultTargetTriple(), stdlibLibraryPath: stdlib
            ), inMemorySources: [consumer: Data(invalid.utf8)]).context
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "\(context.diagnostics.diagnostics)")
        }
    }
}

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
