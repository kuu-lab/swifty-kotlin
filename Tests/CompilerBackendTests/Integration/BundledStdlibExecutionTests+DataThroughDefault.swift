@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func dataClassCopyAppearsInClassMembers(fromArtifact: Bool) throws {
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
            allowDefaultStdlibLibrary: fromArtifact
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

    @Test(arguments: [false, true])
    func testDay14GetOnlyWithOriginalPointSourceAndArtifact(
        useStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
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
    @Test
    func testClassOverrideInheritsBaseDefaultArgument() throws {
        try compileAndRunKotlin(
            """
            open class A { open fun f(x: Int = 1) = "A$x" }
            class B : A() { override fun f(x: Int) = "B$x" }
            fun main() {
                val a: A = B()
                println(a.f())
                println(a.f(2))
                println(B().f())
                println(A().f())
            }
            """,
            expectedOutput: "B1\nB2\nB1\nA1\n",
            moduleName: "KUU655ClassOverrideDefaultArg"
        )
    }

    @Test
    func testInterfaceOverrideInheritsBaseDefaultArgument() throws {
        try compileAndRunKotlin(
            """
            interface I { fun m(x: Int = 5): String }
            class IC : I { override fun m(x: Int) = "IC$x" }
            fun main() {
                val i: I = IC()
                println(i.m())
                println(IC().m())
                println(IC().m(9))
            }
            """,
            expectedOutput: "IC5\nIC5\nIC9\n",
            moduleName: "KUU655InterfaceOverrideDefaultArg"
        )
    }
}
