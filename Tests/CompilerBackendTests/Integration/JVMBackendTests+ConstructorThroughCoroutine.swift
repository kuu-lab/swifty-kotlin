#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmConstructorOptInDoesNotRequireAnAnnotationClass() throws {
        let library = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            @RequiresOptIn
            annotation class ExperimentalThing
            @ExperimentalThing fun marker() = "opted-in"
            class Carrier @OptIn(ExperimentalThing::class) constructor() {
                val value = "opted-in"
            }
            fun main() { println(Carrier().value) }
            """
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Main.kt", source)], name: "app.jar", classpath: [library.path]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let bytecode = try javap(["-v", "-classpath", app.path, "Carrier"])
            #expect(!bytecode.stdout.contains("Lkotlin/OptIn;"))
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + library.path, "MainKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "opted-in\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func contextualFunctionTypeAnnotationsCompileAndRunOnJvm() throws {
        try withWorkspace { root in
            try runM11(
                """
                fun main() {
                    val f: context(String) () -> String = context(a: String) fun() = a
                    println(f("O"))
                }
                """,
                expected: "O\n",
                mode: .jvmJar,
                root: root
            )
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [false, true])
    func coroutineContextRunsOnRepositoryStdlib(precompiled: Bool) throws {
        let library = try ownStdlibLibrary()
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/JVMOwnStdlib/coroutineContextABI.kt")
        try withWorkspace { root in
            let app = root.appendingPathComponent("app.jar")
            if precompiled {
                // Compose and kotlinx.coroutines still use the legacy DefaultImpls calls.
                let compile = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-jvm-default=disable", "-cp", library.path, fixture.path, "-d", app.path], root: root)
                try #require(compile.exitCode == 0, "\(compile.stderr)")
            } else {
                let source = try String(contentsOf: fixture, encoding: .utf8)
                let compile = try m22Build(root: root, sources: [(fixture.lastPathComponent, source)], name: app.lastPathComponent, classpath: [library.path])
                try #require(compile.1 == 0, "\(compile.2.map(\.message))")
            }
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + library.path, "CoroutineContextABIKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout == "first second dispatcher\n")
        }
    }
}
#endif
