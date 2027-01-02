import CompilerJVMABI
import Testing

extension JVMSharedMetadataCarrierTests {
    @Test
    func logicalSuspendCarrierPreservesIndependentClassfileMetadata() throws {
        let continuation = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
        let erased = JVMValueType.reference("java/lang/Object", nullable: true)
        let nullableString = JVMValueType.reference("java/lang/String", nullable: true)
        let rows: [(String, [JVMValueType], JVMValueType, String)] = [
            ("greet", [.int], .string, "(I)Ljava/lang/String;"),
            ("empty", [], .unit, "()V"),
            ("maybe", [nullableString], nullableString, "(Ljava/lang/String;)Ljava/lang/String;"),
            ("count", [], .int, "()I"),
        ]
        for (index, row) in rows.enumerated() {
            let (name, inputs, result, descriptor) = row
            let parameters = inputs + [continuation]
            let metadata = JVMKotlinSuspendFunction(name: name, result: result, sourceResult: nil,
                parameters: inputs.map { .init(name: nil, isNullable: $0.isNullable, sourceType: nil) },
                receiverIsNullable: nil, typeParameters: [])
            let physical = JVMForeignMethod(owner: "fixture/SuspendFixture", name: name,
                descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + erased.descriptor,
                parameters: parameters, result: erased, isStatic: index == 0,
                isInterface: index == 1, isAbstract: index == 1, isFinal: index == 2,
                isProtected: index == 3, kotlinSuspendFunction: metadata)
            let logical = try #require(physical.logicalSuspendMethod)
            #expect(physical.sourceParameters == inputs)
            #expect(physical.sourceResult == result)
            #expect(logical.owner == physical.owner && logical.name == physical.name)
            #expect(logical.descriptor == descriptor && logical.parameters == inputs && logical.result == result)
            #expect(logical.isSuspend && logical.isStatic == physical.isStatic)
            #expect(logical.isInterface == physical.isInterface && logical.isAbstract == physical.isAbstract)
            #expect(logical.isFinal == physical.isFinal && logical.isProtected == physical.isProtected)
        }
        let ordinary = JVMForeignMethod(owner: "fixture/SuspendFixture", name: "ordinary",
            descriptor: "(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;", parameters: [continuation],
            result: erased, isStatic: false, isInterface: false, isAbstract: false)
        #expect(ordinary.sourceParameters == [continuation])
        #expect(ordinary.sourceResult == erased)
        #expect(ordinary.logicalSuspendMethod == nil)
    }
}
