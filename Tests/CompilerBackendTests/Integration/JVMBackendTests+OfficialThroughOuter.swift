#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4741OfficialClasspathInlineCharFunctions(mode: EmitMode) throws {
        let source = """
        fun main() {
            println('5'.isDigit())
            println('\\uD800'.isHighSurrogate())
            println('\\uDC00'.isLowSurrogate())
            println('\\uD800'.isLowSurrogate())
            println('a'.isLowerCase())
            println('A'.isUpperCase())
            println('a'.uppercaseChar())
            println('A'.lowercaseChar())
            println('a'.uppercase())
            println('A'.lowercase())
            println('ß'.uppercase())
            println('İ'.lowercase())
            println('a'.titlecase())
            println(' '.isWhitespace())
            println('a'.toFloat())
            val convert = Char::toFloat
            println(convert('a'))
            println('a'.equals('A', ignoreCase = true))
        }
        """
        let expected = "true\ntrue\ntrue\nfalse\ntrue\ntrue\nA\na\nA\na\nSS\ni\u{307}\nA\ntrue\n97.0\n97.0\ntrue\n"
        try runRuntimeParity(source, expected: expected, mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func openEndRangeMembersLinkWithRuntimeOnlyStdlib(mode: EmitMode) throws {
        let runtimes = [try ownStdlibLibrary().path, try m11Runtime()]
        try withWorkspace { root in
            let source = """
            fun main() {
                val range: OpenEndRange<Char> = 'b'..'d'
                println(range.start)
                println(range.endExclusive)
                println('b' in range)
                println('e' in range)
                println(range.isEmpty())
                val empty: OpenEndRange<Char> = 'd'..'b'
                println(empty.isEmpty())
            }
            """
            let app = try m22Build(
                root: root,
                sources: [("main.kt", source)],
                name: mode == .jvmJar ? "app.jar" : "classes",
                mode: mode,
                classpath: []
            )
            try #require(app.1 == 0, "\(app.2.map(\.message))")

            for runtime in runtimes {
                let result = try java(["-cp", app.0.path + ":" + runtime, "MainKt"])
                #expect(result.stdout == "b\ne\ntrue\nfalse\nfalse\ntrue\n")
                #expect(result.stderr.isEmpty)
            }
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [
        ("fun main() = println(\"asKotlinRandom\") // asJavaRandom", false),
        ("import kotlin.random.asKotlinRandom as convert", true),
        ("fun probe() = \"${source.`asKotlinRandom`()}\"", true),
    ])
    func platformRandomContractLoadsOnlyForSourceReferences(source: String, expected: Bool) throws {
        let path = "Probe.kt"
        let options = CompilerOptions(moduleName: "Probe", inputs: [path], outputPath: "probe.jar", emit: .jvmJar, target: .hostDefault())
        let sources = SourceManager()
        _ = sources.addFile(path: path, contents: Data(source.utf8), origin: .user)
        let ctx = CompilationContext(options: options, sourceManager: sources, diagnostics: DiagnosticEngine(), interner: StringInterner())

        try JVMStdlibCatalog.injectDeclarations(into: ctx)

        #expect(sources.containsFile(path: "<kswiftk-jvm>/platform-random.kt") == expected)
    }
}

extension JVMBackendTests {
    @Test
    func innerClassReadsInheritedOuterPropertyReceiver() throws {
        try assertJVM("""
        open class Base(val count: Int)

        class Outer : Base(7) {
            inner class Inner {
                fun read(): Int = count
            }
        }

        fun main() {
            println(Outer().Inner().read())
        }
        """, "7\n")
    }
}
#endif
