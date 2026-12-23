@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendEnumVarargConstructionTests {
    @Test
    func matchesJVMStorageAndEvaluation() throws {
        _ = try testStdlibArtifactPath()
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
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }
}
