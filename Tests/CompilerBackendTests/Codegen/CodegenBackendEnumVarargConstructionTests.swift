@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendEnumVarargConstructionTests {
    @Test
    func testVarargPropertyUsesStableEntryStorage() throws {
        try assertKotlinOutput(
            """
            enum class E(vararg val items: Int) { A(1, 2) }

            fun main() {
                val items = E.A.items
                println(items === E.A.items)
                items[0] = 7
                println(E.A.items[0])
            }
            """,
            moduleName: "EnumVarargStableStorage",
            expected: "true\n7\n"
        )
    }

    @Test
    func defaultsBeyondTheCallABIMaskRemainEvaluated() throws {
        let precedingParameters = (0 ..< 63).map { "p\($0): Int = \($0)" }.joined(separator: ", ")
        try assertKotlinOutput(
            """
            enum class E(\(precedingParameters), vararg val items: Int, val last: Int = 99) {
                A(items = intArrayOf(1, 2))
            }
            fun main() { println(E.A.last); println(E.A.items.joinToString()) }
            """,
            moduleName: "EnumVarargWideDefaults",
            expected: "99\n1, 2\n"
        )
    }

    @Test
    func parameterPlanSupportsWideNamedDefaultsAndEarlierReferences() throws {
        var parameters = (0 ..< 63).map { index in
            index == 1 ? "val p1: Int = next()" : "val p\(index): Int = \(index)"
        }
        parameters.append("vararg val items: Int")
        parameters.append("val linked: Int = p1 + p62")
        try assertKotlinOutput(
            """
            var counter = 0
            fun next(): Int { counter++; return counter }
            enum class E(\(parameters.joined(separator: ", "))) {
                A(p62 = next(), p0 = next())
            }
            fun main() {
                println("${E.A.p0}:${E.A.p1}:${E.A.p62}:${E.A.items.size}:${E.A.linked}")
                println(counter)
            }
            """,
            moduleName: "EnumWideNamedDefaultPlan",
            expected: "2:3:1:0:4\n3\n"
        )
    }

    @Test
    func secondaryConstructorOnlyEnumRetainsBodyInitialization() throws {
        try assertKotlinOutput(
            """
            enum class E {
                A;
                constructor() {}
                init { println("init") }
            }
            fun main() { println(E.A) }
            """,
            moduleName: "EnumSecondaryConstructorInit",
            expected: "init\nA\n"
        )
    }

    @Test(arguments: [false, true])
    func matchesJVMStorageAndEvaluation(useArtifact: Bool) throws {
        let optimized = TestOptimization.defaultLevel == .O2
        if useArtifact { _ = try testStdlibArtifactPath() }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/enum_entry_vararg_constructor.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "EnumVarargConstruction",
            expected: """
            0
            1
            1, 2, 3
            true
            1, 9, 3
            0
            one
            a, b, c
            s, t
            n, m
            true
            7, text, true
            4, 5
            0
            1, 2, 3, 4
            6, 7
            true
            true
            false
            false
            10, 9
            8, 9
            8, 9
            false
            false
            0
            init:1:2:3:3
            init:6:2:8:6
            2, 3
            4, 5
            1
            6
            6
            true
            """ + "\n",
            optLevel: optimized ? .O2 : .O0,
            allowDefaultStdlibLibrary: useArtifact
        )
    }
}
