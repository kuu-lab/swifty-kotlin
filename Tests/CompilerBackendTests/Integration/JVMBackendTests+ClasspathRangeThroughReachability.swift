#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedRangeKeepsConcreteEndpointProperties() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            data class Day(val number: Int) : Comparable<Day> {
                override fun compareTo(other: Day): Int = number.compareTo(other.number)
            }
            class Days(override val start: Day, override val endInclusive: Day) : ClosedRange<Day> {
                override fun contains(value: Day): Boolean = value >= start && value <= endInclusive
                override fun isEmpty(): Boolean = start > endInclusive
            }
            fun days(): Days = Days(Day(1), Day(3))
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.days
            fun main() {
                println(days().start.number)
                println(days().endInclusive.number)
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "1\n3\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathReachabilityIncludesImplicitSignatureTypes() throws {
        try withWorkspace { root in
            let javaSources = [
                "Factory": "public class Factory { public static Payload make() { return new Payload(); } }",
                "Payload": "public class Payload { public String message() { return \"reachable\"; } }",
                "Unused": "public class Unused {}",
            ]
            let sourceNames = try javaSources.keys.sorted().map { name in
                let filename = name + ".java"
                try javaSources[name]!.write(to: root.appendingPathComponent(filename), atomically: true, encoding: .utf8)
                return filename
            }
            _ = try jvmTool("javac", ["--release", "8", "-d", "deps"] + sourceNames, root: root)
            let classpath = root.appendingPathComponent("deps").path
            let source = "fun main() { println(Factory.make().message()) }"
            try assertJVMOutputInWorkspace(source, root: root, expected: "reachable\n", classpath: [classpath], useJarLauncher: false)
            let options = CompilerOptions(
                moduleName: "JVMTest", inputs: [root.appendingPathComponent("hello.kt").path],
                outputPath: root.appendingPathComponent("hello.jar").path,
                emit: .jvmJar, target: .hostDefault(), jvmClasspath: [classpath]
            )
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            try LoadSourcesPhase().run(ctx)
            try JVMPreparationPhase().run(ctx)
            let imports = try #require(ctx.jvmImports)
            #expect(imports.hasClassFile("Unused"))
            let stubs = imports.declarationFiles.compactMap { imports.sourceClasses[$0]?.name }
            #expect(Set(stubs) == ["Factory", "Payload"])
        }
    }
}
#endif
