import CompilerJVMABI
import Testing

extension JVMSharedMetadataCarrierTests {
    @Test
    func physicalSuspendCarrierLivesInIndependentABI() {
        let continuation = JVMValueType.reference("kotlin/coroutines/Continuation", nullable: false)
        let erased = JVMValueType.reference("java/lang/Object", nullable: true)
        #expect(JVMPhysicalSuspendABI.continuation == continuation)
        #expect(JVMPhysicalSuspendABI.result == erased)
        let many = Array(repeating: JVMValueType.int, count: 33)
        let rows: [([JVMValueType], Int, [JVMValueType], String)] = [
            ([], 0, [continuation], "(Lkotlin/coroutines/Continuation;)Ljava/lang/Object;"),
            ([.int, .string], 0, [.int, .string, continuation], "(ILjava/lang/String;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;"),
            ([.int, .string, .int, erased], 1, [.int, .string, continuation, .int, erased], "(ILjava/lang/String;Lkotlin/coroutines/Continuation;ILjava/lang/Object;)Ljava/lang/Object;"),
            (many + [.int, .int, erased], 2, many + [continuation, .int, .int, erased], "(" + String(repeating: "I", count: 33) + "Lkotlin/coroutines/Continuation;IILjava/lang/Object;)Ljava/lang/Object;"),
        ]
        for (parameters, masks, expected, descriptor) in rows {
            let physical = JVMPhysicalSuspendABI.referenceParameters(parameters, defaultMasks: masks)
            #expect(physical == expected)
            #expect("(" + physical.map(\.descriptor).joined() + ")" + JVMPhysicalSuspendABI.result.descriptor == descriptor)
        }
        let methods: [(String, String, [JVMValueType], JVMValueType, Bool, String)] = [
            ("fixture/Owner", "greet", [.int], .string, false, "(ILkotlin/coroutines/Continuation;)Ljava/lang/Object;"),
            ("kotlin/jvm/functions/Function2", "invoke", [erased], erased, true, "(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;"),
            ("kotlin/jvm/functions/Function2", "other", [erased], .string, true, "(Ljava/lang/Object;Lkotlin/coroutines/Continuation;)Ljava/lang/Object;"),
            ("fixture/Function2", "invoke", [.int], .unit, false, "(ILkotlin/coroutines/Continuation;)Ljava/lang/Object;"),
        ]
        for (owner, name, parameters, result, interface, descriptor) in methods {
            var original = JVMForeignMethod(owner: owner, name: name,
                descriptor: "(" + parameters.map(\.descriptor).joined() + ")" + result.descriptor,
                parameters: parameters, result: result, isStatic: false, isInterface: interface, isAbstract: interface)
            original.isSpecial = !interface
            let physical = original.physicalSuspendABI
            #expect(physical.owner == owner && physical.name == name)
            #expect(physical.descriptor == descriptor && physical.result == erased)
            #expect(physical.parameters == parameters + [owner.hasPrefix("kotlin/jvm/functions/Function") && name == "invoke" ? erased : continuation])
            #expect(physical.isStatic == original.isStatic && physical.isInterface == interface && physical.isAbstract == interface)
            #expect(physical.isSpecial == original.isSpecial)
        }
    }
}
