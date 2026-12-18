#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendErasedBridgeArgumentCastTests {
    private func source(_ filename: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(
            contentsOf: root.appendingPathComponent("Tests/SharedFixtures/Kotlin/\(filename).kt"),
            encoding: .utf8
        )
    }

    @Test(arguments: [true, false])
    func uncheckedGenericArgumentThrowsClassCastException(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            source("unchecked_generic_argument_bridge"),
            moduleName: "UncheckedGenericArgumentBridge",
            expected: "OK\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func uncheckedComparableArgumentThrowsClassCastException() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            source("kuu_3598_erased_comparable_argument_bridge"),
            moduleName: "KUU3598ErasedComparableArgumentBridge",
            expected: "OK\n-1\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [true, false])
    func erasedReferenceArgumentChecksPreserveValidCallsAndRejectBeforeBody(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            source("erased_reference_argument_bridge_controls"),
            moduleName: "ErasedReferenceArgumentBridgeControls",
            expected: "bounded CCE\n3\nchained CCE\n1\n2\nfirst CCE\nsecond CCE\n2\nstring CCE\nOK\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func collectionContainsBridgeReturnsFalseForIncompatibleErasedArguments(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertKotlinOutput(
            source("kuu_2918_contains_any_abstract_set"),
            moduleName: "KUU2918ContainsAnyAbstractSet",
            expected: "false\nfalse\ntrue\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
#endif
