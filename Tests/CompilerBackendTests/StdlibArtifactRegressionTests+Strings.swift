@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testStringLengthPropertyReferencesPreserveGetterABI() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/callable_ref_string_length.kt"
        ), encoding: .utf8)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "StringLengthPropertyReferences",
            expected: """
            [1, 2]
            3
            [0, 6]
            4
            5
            [0, 2, 2]
            6
            6
            6
            6
            [[x], [yy]]
            [z]

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func testBuildStringReceiverGetSharedPath() throws {
        let artifactPath = try Self.ordinaryStdlibArtifact()

        let source = """
        fun main() {
            println(buildString { append("abc"); append(get(1)) })
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: "abcb\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testStringContainsSharedPath() throws {
        let artifactPath = try Self.ordinaryStdlibArtifact()

        let source = """
        fun main() {
            println("Kotlin".contains("otl"))
            println("Kotlin".contains("abc"))
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: "true\nfalse\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testCharSequenceSubSequenceThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.ordinaryStdlibArtifact()

        let source = try diffCaseSource("char_sequence_member_access.kt", file: #filePath)

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: "5\n6\no\nr\nor\n3\nb\nc\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testStringIndentFormattingThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.ordinaryStdlibArtifact()

        let source = #"""
        fun marker(value: String) {
            println(value.replace("\n", "/"))
        }

        fun main() {
            val raw = """
                line1
                line2
            """.trimIndent()
            marker(raw)
            marker("\n    |alpha\n    |beta\n".trimMargin())
            marker("\n    >alpha\n    >beta\n".trimMargin(">"))
            marker("Hello\nWorld".prependIndent())
            marker("Hello\nWorld".prependIndent(">>"))
            marker("  Hello\n  World".replaceIndent())
            marker("  Hello\n  World".replaceIndent("--"))
            marker("\n    |alpha\n    |beta\n".replaceIndentByMargin())
            marker("\n    |alpha\n    |beta\n".replaceIndentByMargin("> ", "|"))
        }
        """#

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: """
            line1/line2
            alpha/beta
            alpha/beta
                Hello/    World
            >>Hello/>>World
            Hello/World
            --Hello/--World
            alpha/beta
            > alpha/> beta

            """,
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }

    @Test
    func testTrimIndentAndMarginConstantResultsAreInterned() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = #"""
        fun constantIndent() = """
            Hello,
            World
        """.trimIndent()

        fun constantMargin() = """
            |Hello,
            |World
        """.trimMargin()

        fun customMargin() = """
            >Hello,
            >World
        """.trimMargin(">")

        fun main() {
            println(constantIndent() === constantIndent())
            println(constantMargin() === constantMargin())
            println(customMargin() === customMargin())
        }
        """#

        try withTemporaryFile(contents: source) { userPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: [userPath],
                moduleName: "StringIndentConstants",
                emit: .executable,
                outputPath: outputBase,
                includeStdlib: false,
                stdlibLibraryPath: artifactPath,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "true\ntrue\ntrue\n")
        }
    }

    @Test
    func testInlineOnlyCallInsideSplicedLambdaThroughSharedStdlibArtifact() throws {
        let artifactPath = try Self.buildStdlibArtifact()

        let source = """
        fun main() {
            val options: Map<String, String> = mapOf("k" to "v", "a" to "b")
            val summary = options.entries.let { entries ->
                entries.sortedBy { it.key }.joinToString(",") { "${it.key}=${it.value}" }
            }
            println(summary)
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "TestModule",
            expected: "a=b,k=v\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath
        )
    }
}
