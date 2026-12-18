@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KUU4091PropertyAccessorParametersTests {
    @Test
    func propertyAccessorParametersHaveAccessorIdentityAndDescriptions() throws {
        try compileAndRunKotlin(
            """
            class C(val v: Int) { var w: Int = 0 }

            fun main() {
                val getter = C::v.getter
                val getterParameter = getter.parameters[0]
                println(getterParameter == C::v.parameters[0])
                println(getterParameter == C::v.getter.parameters[0])
                println(getterParameter.hashCode() == C::v.getter.parameters[0].hashCode())
                println(getterParameter)

                val setter = C::w.setter
                val setterReceiver = setter.parameters[0]
                println(setterReceiver == C::w.parameters[0])
                println(setterReceiver == C::w.setter.parameters[0])
                println(setterReceiver)
                println(setter.parameters[1])
                println(setter.parameters[1] == C::w.setter.parameters[1])

                println(getter.callBy(mapOf(getter.parameters[0] to C(6))))
                val target = C(0)
                setter.callBy(mapOf(setter.parameters[0] to target, setter.parameters[1] to 9))
                println(target.w)
            }
            """,
            expectedOutput: "false\ntrue\ntrue\ninstance parameter of fun C.`<get-v>`(): kotlin.Int\n"
                + "false\ntrue\ninstance parameter of fun C.`<set-w>`(kotlin.Int): kotlin.Unit\n"
                + "parameter #1 null of fun C.`<set-w>`(kotlin.Int): kotlin.Unit\n"
                + "true\n6\n9\n",
            moduleName: "KUU4091PropertyAccessorParameters"
        )
    }
}

@Suite
struct KlibCallArgumentExecutionTests {
    @Test(arguments: ["current", "kotlin-2.3.21"])
    func executesSerializedCalls(library: String) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/CallArguments")
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let klib = fixtures.appendingPathComponent(library + ".klib").path
        try #require(fm.fileExists(atPath: klib))
        let output = directory.appendingPathComponent("consumer").path
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "KlibCallArguments",
            inputs: [fixtures.appendingPathComponent("Consumer.kt").path],
            outputPath: output,
            emit: .executable,
            searchPaths: [klib],
            target: defaultTargetTriple(),
            optLevel: optimization == 0 ? .O0 : .O2,
            frontendFlags: ["no-incremental"],
            stdlibLibraryPath: try testStdlibArtifactPath()
        ))
        try assertCompilationSucceeded(result, context: "KLIB call arguments (\(library), O\(optimization))")
        let importDiagnostics = result.diagnostics.filter {
            ["KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
        }
        try #require(importDiagnostics.isEmpty, "\(importDiagnostics.map(\.message))")
        let run = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
        #expect(run.exitCode == 0, "\(run.stderr)")
        #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "37\n48\n0\n3\n9636408\n50665\n")
    }
}
