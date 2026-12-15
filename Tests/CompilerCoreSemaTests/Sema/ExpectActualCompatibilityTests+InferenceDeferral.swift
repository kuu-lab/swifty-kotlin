#if canImport(Testing)
@testable import CompilerTestSupport
import Testing

extension ExpectActualCompatibilityTests {
    @Test
    func inferenceDeferralValidatesPublishedPropertyAndReturnTypes() throws {
        _ = try semaContext(
            from: [
                """
                expect val acceptedProperty: Int
                expect val rejectedProperty: Int
                expect fun acceptedFunction(): Int
                expect fun rejectedFunction(): Int
                """,
                """
                actual val acceptedProperty = 1
                actual val rejectedProperty = "value"
                actual fun acceptedFunction() = 1
                actual fun rejectedFunction() = "value"
                """,
            ],
            expecting: [
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'rejectedProperty'. The actual declaration's inferred type"),
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'rejectedFunction'. The actual declaration's inferred type"),
            ],
            includeStdlib: false
        )
    }

    @Test
    func inferenceDeferralRejectsExplicitTypesAndBlockBodiesDuringMatching() throws {
        _ = try semaContext(
            from: [
                """
                expect val explicitProperty: Int
                expect fun explicitFunction(): Int
                expect fun blockFunction(): Int
                """,
                """
                actual val explicitProperty: Any? = 1
                actual fun explicitFunction(): Any = 1
                actual fun blockFunction() {}
                """,
            ],
            expecting: [
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'explicitProperty'. Found 1 actual candidates"),
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'explicitFunction'. Found 1 actual candidates"),
                .error("KSWIFTK-MPP-UNRESOLVED", containing: "'blockFunction'. Found 1 actual candidates"),
            ],
            includeStdlib: false
        )
    }
}
#endif
