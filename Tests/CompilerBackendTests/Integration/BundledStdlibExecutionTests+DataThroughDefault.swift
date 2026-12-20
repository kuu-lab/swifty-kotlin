@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func dataClassCopyAppearsInClassMembers() throws {
        try compileAndRunKotlin(
            """
            data class Point(val name: String, var age: Int)
            data class Single(val e: Int)
            class Regular(val x: Int) {
                fun f(): Int = x
            }

            fun main() {
                println(Point::class.members.map { it.name }.sorted())
                println(Single::class.members.map { it.name }.sorted())
                println(Regular::class.members.map { it.name }.sorted())
                println(Point::class.members.first { it.name == "copy" }.returnType)
            }
            """,
            expectedOutput: """
            [age, component1, component2, copy, equals, hashCode, name, toString]
            [component1, copy, e, equals, hashCode, toString]
            [equals, f, hashCode, toString, x]
            Point
            """ + "\n",
            moduleName: "DataClassCopyReflection",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testForwardSingletonInitializationRemainsLazy() throws {
        try compileAndRunKotlin(
            try diffCaseSource("forward_companion_initialization.kt", file: #filePath),
            expectedOutput: "0\n9\n0\n-1\n1\n-1\n1\n42\n2\n41\n2\ncaught\n7\n",
            moduleName: "KUU2036ForwardSingletonInitialization",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }

    @Test(arguments: [false, true], [0, 2])
    func testDay14GetOnlyWithOriginalPointSourceAndArtifact(
        useStdlibLibrary: Bool,
        optimization: Int
    ) throws {
        let fixtures = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/aoc-day14-get-only")
        let sources = try ["Grid.kt", "Point2D.kt"].map {
            try String(contentsOf: fixtures.appendingPathComponent($0), encoding: .utf8)
        }
        try compileAndRunKotlinSources(
            sources,
            expectedOutput: "done\n",
            moduleName: "KUU2036Day14GetOnly",
            allowDefaultStdlibLibrary: useStdlibLibrary,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
}
