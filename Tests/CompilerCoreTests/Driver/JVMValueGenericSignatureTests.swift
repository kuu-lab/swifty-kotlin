@testable import CompilerCore
import Testing

@Suite struct JVMValueGenericSignatureTests {
    private let wrapper = JVMValueType.reference("Box", nullable: false)
    private let list = JVMValueType.reference("java/util/List", nullable: false)
    private let object = JVMValueType.reference("java/lang/Object", nullable: false)

    @Test func reconstructsFormalsReceiverInputAndOutput() throws {
        let source = method(
            "<A:Ljava/lang/Object;>(LBox<+Ljava/lang/String;>;LBox<-[TA;>;TA;)LBox<*>;",
            parameters: [wrapper, wrapper, object],
            result: wrapper
        )
        let physical = JVMFunctionReference(name: "test", parameters: [list, list, list, object], result: list, owner: "Box")
        let values = ["Box": ("Ljava/util/List<TT;>;", "Ljava/util/List<+TT;>;", ["T"])]
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 1, values: values) ==
            "<A:Ljava/lang/Object;>(Ljava/util/List<+TT;>;Ljava/util/List<Ljava/lang/String;>;Ljava/util/List<+[TA;>;TA;)Ljava/util/List<Ljava/lang/Object;>;")
    }

    @Test func substitutesNestedOwnerArgumentsAndRetriesExpandedOutput() throws {
        let nested = "L例/外<Ljava/lang/String;>.内<Ljava/util/List<T型;>;>;"
        let template = String(repeating: "TT;", count: 12)
        let source = method("(LBox<\(nested)>;)V", parameters: [wrapper])
        let physical = JVMFunctionReference(name: "test", parameters: [list], result: .unit)
        let values = ["Box": ("Ljava/util/List<TT;>;", "L例/外<\(template)>.内<TT;>;", ["T"])]
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 0, values: values) ==
            "(L例/外<\(String(repeating: nested, count: 12))>.内<\(nested)>;)V")
    }

    @Test func retainsUnchangedTypesAndUsesErasedDescriptorsForArrayAndVariableCarriers() throws {
        let other = JVMValueType.reference("Other", nullable: false)
        let source = method("(LBox<*>;LOther<TT;>;LBox<*>;)LOther<TT;>;", parameters: [wrapper, other, wrapper], result: other)
        let array = JVMValueType.reference("[Ljava/lang/Object;", nullable: false)
        let physical = JVMFunctionReference(name: "test", parameters: [.int, .long, array, object, wrapper], result: object)
        let values = ["Box": ("[TT;", "[TT;", ["T"]), "Other": ("TT;", "TT;", ["T"])]
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 2, values: values) ==
            "(IJ[Ljava/lang/Object;Ljava/lang/Object;LBox<*>;)Ljava/lang/Object;")
        #expect(try adaptedValueSignature(source, reference: physical, receiverOffset: 1, values: values) == nil)
    }

    private func method(_ signature: String, parameters: [JVMValueType], result: JVMValueType = .unit) -> JVMFunction {
        JVMFunction(
            reference: JVMFunctionReference(name: "test", parameters: parameters, result: result),
            isPrivate: false,
            locals: [],
            parameterCount: parameters.count,
            instructions: [],
            parameterNames: [],
            isInternal: false,
            genericSignature: signature
        )
    }
}
