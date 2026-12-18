@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct PrimitiveIdentityEqualityTests {
    @Test(arguments: [false, true])
    func boxedBooleanSingletonIdentity(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/boxed_boolean_identity.kt"
        ), encoding: .utf8)
        if useArtifact {
            _ = try testStdlibArtifactPath()
        }
        try assertKotlinOutput(
            source,
            moduleName: "BoxedBooleanIdentity",
            expected: """
            true
            true
            false
            true
            true
            true
            true
            false
            true
            true
            true
            true
            false
            true
            false
            """ + "\n",
            optLevel: optimization == 0 ? .O0 : .O2,
            allowDefaultStdlibLibrary: useArtifact
        )
    }

    @Test(arguments: [false, true])
    func matchesJVMPrimitiveAndBoxedIdentity(useArtifact: Bool) throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/primitive_identity_equality.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "PrimitiveIdentityEquality",
            expected: """
            true
            true
            true
            false
            true
            true
            true
            false
            false
            true
            true
            false
            false
            true
            true
            false
            false
            true
            true
            false
            false
            true
            true
            false
            true
            false
            false
            true
            true
            false
            false
            true
            false
            true
            false
            true
            false
            true
            true
            false
            true
            false
            """ + "\n",
            allowDefaultStdlibLibrary: useArtifact
        )
    }
}
