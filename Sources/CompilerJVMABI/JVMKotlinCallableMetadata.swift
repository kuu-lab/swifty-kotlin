// Neutral classfile metadata records. Decoding and access policy stay in the
// compiler frontend; classfile model consumers share these package values.

package struct JVMKotlinCallableTypeParameter {
    package let name: String
    package let bounds: [String]

    package init(name: String, bounds: [String]) {
        self.name = name
        self.bounds = bounds
    }
}

package struct JVMKotlinSuspendFunction {
    package struct Parameter {
        package let name: String?
        package let isNullable: Bool
        package let sourceType: String?

        package init(name: String?, isNullable: Bool, sourceType: String?) {
            self.name = name
            self.isNullable = isNullable
            self.sourceType = sourceType
        }
    }

    package let name: String
    package let result: JVMValueType
    package let sourceResult: String?
    package let parameters: [Parameter]
    package let receiverIsNullable: Bool?
    package let typeParameters: [JVMKotlinCallableTypeParameter]

    package init(name: String, result: JVMValueType, sourceResult: String?, parameters: [Parameter],
                 receiverIsNullable: Bool?, typeParameters: [JVMKotlinCallableTypeParameter]) {
        self.name = name
        self.result = result
        self.sourceResult = sourceResult
        self.parameters = parameters
        self.receiverIsNullable = receiverIsNullable
        self.typeParameters = typeParameters
    }
}

package struct JVMKotlinTopLevelProperty {
    package let name: String
    package var typeParameters: [JVMKotlinCallableTypeParameter] = []
    package let receiver: String?
    package let result: String
    package let getterName: String
    package let getterDescriptor: String

    package init(name: String, typeParameters: [JVMKotlinCallableTypeParameter] = [], receiver: String?,
                 result: String, getterName: String, getterDescriptor: String) {
        self.name = name
        self.typeParameters = typeParameters
        self.receiver = receiver
        self.result = result
        self.getterName = getterName
        self.getterDescriptor = getterDescriptor
    }
}
