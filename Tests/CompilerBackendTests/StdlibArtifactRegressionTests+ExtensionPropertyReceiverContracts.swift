@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testLocalClassWritesPrivateMemberExtensionProperty() throws {
        let optLevel = try #require(OptimizationLevel(rawValue: 0))
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        class A {
            var result = "Fail"

            private var Int.foo: String
                get() = result
                private set(value) {
                    result = value
                }

            fun run(): String {
                class O {
                    fun run() {
                        42.foo = "OK"
                    }
                }
                O().run()
                return (-42).foo
            }
        }

        fun box(): String = A().run()

        class Owner {
            var result = "FAIL"

            private var Int.value: String
                get() = result
                private set(value) {
                    result = value
                }

            fun run(): String {
                class Local {
                    fun write() { 42.value = "OK" }
                }
                Local().write()
                return (-42).value
            }

            fun directWrite(): String {
                42.value = "OK"
                return (-42).value
            }
        }

        fun minimumBox(): String = Owner().run()

        var publicResult = "FAIL"
        var Int.publicValue: String
            get() = publicResult
            set(value) { publicResult = value }

        fun publicExtensionControl(): String {
            class Local { fun write() { 42.publicValue = "OK" } }
            Local().write()
            return publicResult
        }

        fun main() {
            println(box())
            println(minimumBox())
            println(Owner().directWrite())
            println(publicExtensionControl())
        }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let options = CompilerOptions(
                moduleName: "LocalPrivateExtensionSetter",
                inputs: [inputPath],
                outputPath: output,
                emit: .executable,
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            let ctx = CompilationContext(
                options: options,
                sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try assertNoDiagnosticErrors(ctx)
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: output, arguments: [], timeout: 10)
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "OK\nOK\nOK\nOK\n")
            #expect(result.stderr.isEmpty)
        }
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testSmartCastThisResolvesTopLevelExtensionProperty() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        open class KFoo {
            fun foo(): String {
                if (this is KFooQux) return qux
                return "FAIL"
            }
            fun fooInferred(): String {
                if (this is KFooQux) return quxInferred
                return "FAIL"
            }
        }
        class KFooQux : KFoo()
        val KFooQux.qux: String get() = "OK"
        val KFooQux.quxInferred get() = "OK2"
        fun box(): String = KFooQux().foo()
        fun boxInferred(): String = KFooQux().fooInferred()

        open class Base {
            fun read(): String {
                if (this is Child) return marker
                return "FAIL"
            }
        }
        class Child : Base()
        val Child.marker: String get() = "OK"

        fun Base.explicitRead(): String {
            if (this is Child) return this.marker
            return "FAIL"
        }
        fun concreteRead(value: Child): String = value.marker

        fun main() {
            println(box())
            println(boxInferred())
            println(Child().read())
            println(Child().explicitRead())
            println(concreteRead(Child()))
        }
        """
        let input = directory.appendingPathComponent("kuu2451.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("kuu2451").path
        let options = CompilerOptions(
            moduleName: "KUU2451SmartCastThisExtensionProperty",
            inputs: [input.path],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: .O0,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == "OK\nOK2\nOK\nOK\nOK\n")
    }
}
