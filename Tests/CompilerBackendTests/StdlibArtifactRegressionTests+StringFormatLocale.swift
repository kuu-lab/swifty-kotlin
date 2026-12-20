@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testStringFormatLocaleOverloadsResolve() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        import java.util.Locale

        fun String.myfmt(l: Locale?, vararg a: Any?): String = this
        fun String.myfmt(vararg a: Any?): String = this

        fun main() {
            println("%s".format(Locale("en")))
            println("%s".format(Locale("en"), "x"))
            val l: Locale? = null
            println("%s".format(l, "x"))
            println("%s".format(null, "x"))
            println("%s".format("a"))
            println("%s".format("a", "b"))
            println(format("%s", Locale("en"), "x"))
            println(String.format(Locale("en"), "%s", "x"))
            println('a'.uppercase(Locale("en")))
            val x: Any = Locale("en")
            println("%s".myfmt(Locale("en")))
            println("%s".myfmt(Locale("en"), "x"))
            println("%s".myfmt(l, "x"))
            println("%s".myfmt("a", "b"))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            try assertNoDiagnosticErrors(ctx)
        }
    }

    @Test
    func testStringFormatLocaleExtensionOutput() throws {
        let optLevel: OptimizationLevel = .O0
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("string_format_locale_extension.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "StringFormatLocaleExtension",
            expected: """
            literal
            x
            nullable
            a|b
            null
            a
            a|b
            companion
            A
            true

            """,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
