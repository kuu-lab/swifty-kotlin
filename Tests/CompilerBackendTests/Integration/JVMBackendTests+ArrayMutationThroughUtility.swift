#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func arrayMutationsRunOnRepositoryStdlib(precompiled: Bool) throws {
        let library = try ownStdlibLibrary()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib/arrayMutationABI.kt")
        try withWorkspace { root in
            let app = root.appendingPathComponent("app.jar")
            if precompiled {
                let compile = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, fixture.path, "-d", app.path], root: root)
                try #require(compile.exitCode == 0, "\(compile.stderr)")
            } else {
                let source = try String(contentsOf: fixture, encoding: .utf8)
                let compile = try m22Build(root: root, sources: [(fixture.lastPathComponent, source)], name: app.lastPathComponent, classpath: [library.path])
                try #require(compile.1 == 0, "\(compile.2.map(\.message))")
            }
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + library.path, "ArrayMutationABIKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "ok\n")
        }
    }
}


extension JVMBackendTests {
    @Test
    func arrayUtilitiesRunAgainstRepositoryStdlib() throws {
        let repository = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let fixture = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_utility_ops.kt")
        let expected = try String(
            contentsOf: repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/array_utility_ops.expected"),
            encoding: .utf8
        )
        let source = try String(contentsOf: fixture, encoding: .utf8)

        try withWorkspace { root in
            let path = "kotlin/collections/ArrayUtilities.kt.tmpl"
            let template = repository.appendingPathComponent("Sources/CompilerCore/Stdlib/jvm/\(path)")
            let outputs = try BundledStdlibTemplate.expand(Data(contentsOf: template), at: path)
            try #require(outputs.map(\.relativePath) == ["kotlin/collections/ArrayUtilities"])
            let implementation = root.appendingPathComponent("ArrayUtilities.kt")
            try outputs[0].contents.write(to: implementation)
            let implementationJar = root.appendingPathComponent("array-utilities.jar")
            // Put the repository facade before kotlin-stdlib so execution uses this implementation.
            _ = try jvmTool("kotlinc", ["-nowarn", "-Xallow-kotlin-package", implementation.path, "-d", implementationJar.path], root: root)

            let runtime = try m11Runtime()
            try assertJVMOutputInWorkspace(source, root: root, expected: expected, mode: .jvmClass, runtimeClasspath: [implementationJar.path] + runtime.components(separatedBy: ":"), useJarLauncher: false)
        }
    }
}
#endif
