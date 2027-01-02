import CompilerJVMABI
import Testing

extension JVMSharedMetadataCarrierTests {
    @Test
    func physicalMemberKeyUsesFullOwnerScopedDescriptor() {
        let sequence = JVMValueType.reference("java/lang/CharSequence", nullable: false)
        let rows: [(String, String, [JVMValueType], JVMValueType, String)] = [
            ("fixture/Impl", "value", [], .string, "value()Ljava/lang/String;"),
            ("fixture/Impl", "value", [], sequence, "value()Ljava/lang/CharSequence;"),
            ("fixture/Other", "value", [], .string, "value()Ljava/lang/String;"),
            ("fixture/Overloads", "pick", [.int], .string, "pick(I)Ljava/lang/String;"),
            ("fixture/Overloads", "pick", [.string], .string, "pick(Ljava/lang/String;)Ljava/lang/String;"),
        ]
        var keys: [String] = []
        for (owner, name, parameters, result, expected) in rows {
            let descriptor = "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor
            let method = JVMForeignMethod(owner: owner, name: name, descriptor: descriptor,
                parameters: parameters, result: result, isStatic: false, isInterface: false, isAbstract: false)
            let key = jvmMemberKey(method)
            #expect(key == expected)
            keys.append(key)
        }
        #expect(keys[0] != keys[1])
        #expect(keys[0] == keys[2])
        #expect(keys[3] != keys[4])
        #expect(Set(keys).count == 4)
    }
}
