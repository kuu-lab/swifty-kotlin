#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func regexToPatternReturnsTheStoredJDKPattern() throws {
        let official = try m11Runtime().components(separatedBy: ":")
        let own = try ownStdlibLibrary()
        let archive = try ZipArchive(data: Data(contentsOf: own))
        #expect(!archive.entries.contains { $0.name.hasPrefix("java/util/regex/") })
        let probe = """
        fun inspectPattern() {
            val regex = Regex("a+", setOf(RegexOption.IGNORE_CASE, RegexOption.MULTILINE))
            val pattern = regex.toPattern()
            println(pattern === regex.toPattern())
            println(pattern.pattern())
            println(pattern.flags())
            println(pattern.matcher("AaA").matches())
            println(pattern.matcher("ba").matches())
            val literal = Regex.fromLiteral("a+")
            val quoted = literal.toPattern()
            println(quoted === literal.toPattern())
            println(quoted.pattern())
            println(quoted.flags())
            println(quoted.matcher("a+").matches())
            println(quoted.matcher("aaa").matches())
            println(quoted !== pattern)
        }
        """
        let typed = """
        import java.util.regex.Pattern

        class Local {
            fun toPattern(): String = "local"
        }

        fun physical(value: Regex): Pattern = value.toPattern()

        fun main() {
            inspectPattern()
            val regex = Regex("a+", RegexOption.IGNORE_CASE)
            val pattern: Pattern = physical(regex)
            println(pattern === regex.toPattern())
            println(pattern.matcher("AAA").matches())
            println(Local().toPattern())
            val missing: Regex? = null
            println(missing?.toPattern() == null)
        }
        """
        let inferred = "true\na+\n74\ntrue\nfalse\ntrue\na+\n16\ntrue\nfalse\ntrue\n"
        let explicit = "true\ntrue\nlocal\ntrue\n"
        try withWorkspace { root in
            let sources = [("Probe.kt", probe), ("Typed.kt", typed)]
            for (file, source) in sources {
                try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            }
            let reference = root.appendingPathComponent("reference.jar")
            let build = try jvmTool("kotlinc", ["Probe.kt", "Typed.kt", "-d", reference.path], root: root)
            try #require(build.exitCode == 0, "\(build.stderr)")
            func verify(_ app: URL, classpath: [String], name: String, expected: String) throws {
                let cp = ([app.path] + classpath).joined(separator: ":")
                let run = try java(["-cp", cp, name])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stdout == expected)
                #expect(run.stderr.isEmpty)
            }
            for (index, classpath) in [official, [own.path]].enumerated() {
                try verify(reference, classpath: classpath, name: "TypedKt", expected: inferred + explicit)
                for mode in [EmitMode.jvmClass, .jvmJar] {
                    let name = "consumer-\(index)" + (mode == .jvmJar ? ".jar" : "-classes")
                    let (app, status, diagnostics) = try m22Build(
                        root: root, sources: sources, name: name, mode: mode, classpath: classpath
                    )
                    try #require(status == 0, "\(diagnostics.map(\.message))")
                    let bytecode = try javap(["-classpath", app.path, "-c", "-s", "TypedKt"])
                    #expect(bytecode.stdout.contains("(Lkotlin/text/Regex;)Ljava/util/regex/Pattern;"))
                    #expect(bytecode.stdout.contains("kotlin/text/Regex.toPattern:()Ljava/util/regex/Pattern;"))
                    try verify(app, classpath: classpath, name: "TypedKt", expected: inferred + explicit)
                }
            }
            let (app, status, diagnostics) = try m22Build(
                root: root, sources: [("Probe.kt", probe + "\nfun main() = inspectPattern()")],
                name: "catalog", mode: .jvmClass
            )
            try #require(status == 0, "\(diagnostics.map(\.message))")
            try verify(app, classpath: [own.path], name: "ProbeKt", expected: inferred)
        }
    }

    @Test
    func regexToPatternRejectsInvalidResultAndNullableReceiver() throws {
        try assertJVMDiagnostics(
            """
            fun wrong(value: Regex): String = value.toPattern()
            fun nullable(value: Regex?) = value.toPattern()
            """,
            expectedDiagnostics: [
                .error("KSWIFTK-SEMA-0469"),
                .error("KSWIFTK-SEMA-0002"),
            ],
            forbidICE: true,
            outputShouldBeAbsent: true
        )
    }
}
#endif
