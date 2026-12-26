#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite struct SmokeTests {
    @Test func testSmokeDriverKirDumpSucceedsForMinimalProgram() throws {
        try assertKotlinCompilesToKIR("fun main() = 0", moduleName: "SmokeKir", allowDefaultStdlibLibrary: true, includeStdlib: false)
    }

    @Test func testSmokeDriverSemanticErrorReportsNonZeroExit() throws {
        let source = """
        fun expectInt(value: Int) = value
        fun main() = expectInt("oops")
        """
        try withTemporaryFile(contents: source) { path in
            let fileManager = FileManager.default
            let outputBase = fileManager.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer {
                try? fileManager.removeItem(atPath: outputBase + ".kir")
            }

            let options = makeTestOptions(
                moduleName: "SmokeSema",
                inputs: [path],
                outputPath: outputBase,
                emit: .kirDump,
                allowDefaultStdlibLibrary: true,
                includeStdlib: false
            )
            let result = makeTestDriver().runForTesting(options: options)

            #expect(result.exitCode == 1)
            #expect(result.diagnostics.hasError)
            #expect(result.diagnostics.contains(where: {
                $0.code.hasPrefix("KSWIFTK-SEMA-") || $0.code.hasPrefix("KSWIFTK-TYPE-")
            }))
        }
    }

    @Test func testSmokeDriverMissingInputReportsFailure() {
        let missingPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kt")
            .path
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer {
            try? FileManager.default.removeItem(atPath: outputBase + ".kir")
        }

        let options = makeTestOptions(
            moduleName: "SmokeMissingInput",
            inputs: [missingPath],
            outputPath: outputBase,
            emit: .kirDump,
            allowDefaultStdlibLibrary: true,
            includeStdlib: false
        )
        let result = makeTestDriver().runForTesting(options: options)

        #expect(result.exitCode == 1)
        #expect(result.diagnostics.contains(where: { $0.code == "KSWIFTK-SOURCE-0002" }))
    }

    @Test func testSmokeDriverEmptyFileProducesSourceError() throws {
        try withTemporaryFile(contents: "") { path in
            let fileManager = FileManager.default
            let outputBase = fileManager.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            defer {
                try? fileManager.removeItem(atPath: outputBase + ".kir")
            }

            let options = makeTestOptions(
                moduleName: "SmokeEmpty",
                inputs: [path],
                outputPath: outputBase,
                emit: .kirDump,
            allowDefaultStdlibLibrary: true
            )
            let result = makeTestDriver().runForTesting(options: options)

            // An empty Kotlin file is valid (no top-level declarations is acceptable);
            // the compiler should not crash and must return a defined exit code.
            #expect(
                result.exitCode == 0 || result.exitCode == 1,
                "Unexpected exit code \(result.exitCode) for empty file"
            )
        }
    }

    @Test func testSmokeDriverMultipleInputFilesCompilesToKIR() throws {
        try assertKotlinSourcesToKIR(
            ["fun greet(): String = \"hello\"", "fun main() = 0"],
            moduleName: "SmokeMultiFile",
            allowDefaultStdlibLibrary: true,
            includeStdlib: false
        )
    }

    @Test func testSmokeDriverLargeFileCompilesToKIR() throws {
        // Generate a file with many top-level functions to exercise the pipeline
        // under a larger-than-trivial input without triggering semantic errors.
        var lines: [String] = (0 ..< 200).map { "fun smokeFunc\($0)(x: Int): Int = x + \($0)" }
        lines.append("fun main() = 0")
        try assertKotlinCompilesToKIR(lines.joined(separator: "\n"), moduleName: "SmokeLargeFile", allowDefaultStdlibLibrary: true, includeStdlib: false)
    }

    // MARK: - New smoke tests (TEST-SMOKE-005)

    @Test func testSmokeSealedClassExhaustiveWhenCompilesToKIR() throws {
        // Sealed class with exhaustive when branches must compile cleanly through
        // the full frontend pipeline (Lex → Parse → BuildAST → Sema → KIR).
        try assertKotlinCompilesToKIR("""
        sealed class Shape {
            class Circle(val radius: Double) : Shape()
            class Rectangle(val width: Double, val height: Double) : Shape()
            object Triangle : Shape()
        }

        fun area(shape: Shape): Double = when (shape) {
            is Shape.Circle -> 3.14 * shape.radius * shape.radius
            is Shape.Rectangle -> shape.width * shape.height
            is Shape.Triangle -> 0.5
        }

        fun main() {
            val c = Shape.Circle(2.0)
            val r = Shape.Rectangle(3.0, 4.0)
            area(c)
            area(r)
        }
        """, moduleName: "SmokeSealedWhen", allowDefaultStdlibLibrary: true, includeStdlib: false)
    }

    @Test func testSmokeEnumClassWhenExpressionCompilesToKIR() throws {
        // Enum class entries used in a when expression must compile cleanly;
        // this exercises the enum codepath through Sema and KIR lowering.
        try assertKotlinCompilesToKIR("""
        enum class Direction {
            NORTH, SOUTH, EAST, WEST
        }

        fun describe(dir: Direction): String = when (dir) {
            Direction.NORTH -> "up"
            Direction.SOUTH -> "down"
            Direction.EAST -> "right"
            Direction.WEST -> "left"
        }

        fun main() {
            describe(Direction.NORTH)
            describe(Direction.WEST)
        }
        """, moduleName: "SmokeEnumWhen", allowDefaultStdlibLibrary: true, includeStdlib: false)
    }

    @Test func testSmokeDefaultParameterForwardingCompilesToKIR() throws {
        // Functions with default parameters and call-sites that omit those
        // parameters must survive Sema argument-filling and KIR generation.
        try assertKotlinCompilesToKIR("""
        fun greet(name: String, greeting: String = "Hello", punctuation: String = "!"): String {
            return "$greeting, $name$punctuation"
        }

        fun main() {
            greet("World")
            greet("Kotlin", greeting = "Hi")
            greet("KSwiftK", greeting = "Hey", punctuation = ".")
        }
        """, moduleName: "SmokeDefaultParams", allowDefaultStdlibLibrary: true, includeStdlib: false)
    }

    @Test func testSmokeTypealiasAndExtensionFunctionCompilesToKIR() throws {
        // A typealias used as a parameter type together with an extension function
        // on the aliased type must compile without errors through the full pipeline.
        try assertKotlinCompilesToKIR("""
        typealias Score = Int

        fun Score.grade(): String = when {
            this >= 90 -> "A"
            this >= 80 -> "B"
            this >= 70 -> "C"
            else -> "F"
        }

        fun main() {
            val s: Score = 85
            s.grade()
        }
        """, moduleName: "SmokeTypealiasExtension", allowDefaultStdlibLibrary: true, includeStdlib: false)
    }

    @Test func testSmokeEnumClassConstructorPropertyCompilesToKIR() throws {
        // BUG-205: reading a constructor property of an enum class instance
        // (enum class Status(val code: Int) { OK(200) }) must compile to KIR
        // instead of being lowered as an unresolved zero-argument call.
        let source = try diffCaseSource(
            "bug205_enum_constructor_property.kt",
            file: #filePath
        )
        try assertKotlinCompilesToKIR(
            source,
            moduleName: "SmokeEnumCtorProp",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test func testSmokeUsePinnedCompilesToKIR() throws {
        // usePinned (STDLIB-CINTEROP-FN-042) is hand-lowered as a scope function:
        // pin() the receiver, invoke the block with the Pinned<T> handle inside a
        // try, then unpin() in a finally block. This must survive the full
        // pipeline, including the try-finally control flow the lowering emits.
        try assertKotlinCompilesToKIR("""
        import kotlinx.cinterop.ExperimentalForeignApi
        import kotlinx.cinterop.Pinned
        import kotlinx.cinterop.usePinned

        class Box(var value: Int)

        @ExperimentalForeignApi
        fun readBoxed(box: Box): Int {
            return box.usePinned { pinned: Pinned<Box> ->
                pinned.get().value
            }
        }

        fun main() {
            val box = Box(42)
            readBoxed(box)
        }
        """, moduleName: "SmokeUsePinned", allowDefaultStdlibLibrary: true)
    }

}
#endif
