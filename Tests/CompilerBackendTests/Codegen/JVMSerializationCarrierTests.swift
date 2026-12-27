@testable import CompilerCore
import Testing

struct JVMSerializationCarrierTests {
    @Test func nullableSerializerKindsUseExpectedJVMBoxNames() {
        let expected = [
            "java/lang/Boolean", "java/lang/Byte", "java/lang/Short",
            "java/lang/Character", "java/lang/Integer", "java/lang/Long",
            "java/lang/Float", "java/lang/Double", "java/lang/String",
        ]
        #expect(JVMSerialKind.allCases.count == expected.count)
        for (kind, name) in zip(JVMSerialKind.allCases, expected) {
            #expect(kind.nullableType == .reference(name, nullable: true))
        }
    }
}
