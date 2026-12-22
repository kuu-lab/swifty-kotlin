#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendGenericOverrideBridgeTests {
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

    @Test
    func testGenericPropertyGetterBridgeRejectsWrongTypeArgument() throws {
        try assertKotlinOutput(
            source("kuu_3670_generic_property_bridge_test20"),
            moduleName: "KUU3670GenericPropertyGetterBridge",
            expected: "OK\n"
        )
    }

    @Test
    func testGenericNullablePropertySetterAndGetterBridgeRejectWrongType() throws {
        try assertKotlinOutput(
            source("kuu_3670_generic_property_bridge_test21"),
            moduleName: "KUU3670GenericNullablePropertyBridge",
            expected: "OK\n"
        )
    }

    @Test
    func testGenericOverrideBridgeWithNothingParameter() throws {
        try assertKotlinOutput(
            source("kuu_3670_generic_property_bridge_test24"),
            moduleName: "KUU3670GenericNothingOverrideBridge",
            expected: "OK\n"
        )
    }

    @Test
    func testNullableValueClassPayloadThroughGenericSuperclassCallback() throws {
        let source = """
        inline fun <T, R> T?.let(block: (T) -> R): R? {
            if (this == null) return null
            return block(this)
        }
        abstract class C<T> {
            fun foo(v: T?, x: (T) -> Any?) = v?.let { x(it) }
        }
        value class V(val value: Any?)
        class D : C<V>()
        class Payload
        fun main() {
            val expected = Payload()
            val result = D().foo(V(expected)) { it.value }
            if (result !== expected) {
                val divisor = 0
                1 / divisor
            }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "NullableValueClassGenericSuperclassCallback",
            expected: "",
            includeStdlib: false,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false
        )
    }

    @Test
    func testPrimitiveParameterVtableBridgeCheckcastsArgument() throws {
        try assertKotlinOutput(
            source("kuu_3172_generic_primitive_bridge_test22"),
            moduleName: "KUU3172PrimitiveBridgeCheckcast",
            expected: "OK\n"
        )
    }

    @Test
    func testPrimitiveParameterBridgeVariants() throws {
        try assertKotlinOutput(
            source("kuu_3172_generic_primitive_bridge_variants"),
            moduleName: "KUU3172PrimitiveBridgeVariants",
            expected: "OK\n"
        )
    }

}
#endif
