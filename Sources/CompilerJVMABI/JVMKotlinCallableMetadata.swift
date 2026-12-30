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

package struct JVMKotlinFunction {
    package typealias TypeParameter = JVMKotlinCallableTypeParameter

    package struct Parameter {
        /// Root function-type facts from actual Kotlin metadata. Ordinary
        /// class/type-parameter source text never supplies callback authority.
        package struct CallbackShape: Equatable {
            package let isNullable: Bool
            package let isComposable: Bool
            package let contextParameterCount: Int

            package init(isNullable: Bool, isComposable: Bool, contextParameterCount: Int) {
                self.isNullable = isNullable
                self.isComposable = isComposable
                self.contextParameterCount = contextParameterCount
            }
        }

        package let name: String?
        package let sourceType: String
        package let isVararg: Bool
        package let hasDefaultValue: Bool
        package var isCrossinline = false
        package var isNoinline = false
        package let callbackShape: CallbackShape?
        package let containsFunctionType: Bool

        package init(name: String?, sourceType: String, isVararg: Bool, hasDefaultValue: Bool,
                     isCrossinline: Bool = false, isNoinline: Bool = false, callbackShape: CallbackShape? = nil,
                     containsFunctionType: Bool = false) {
            self.name = name
            self.sourceType = sourceType
            self.isVararg = isVararg
            self.hasDefaultValue = hasDefaultValue
            self.isCrossinline = isCrossinline
            self.isNoinline = isNoinline
            self.callbackShape = callbackShape
            self.containsFunctionType = containsFunctionType || callbackShape != nil
        }
    }

    package let name: String
    package let jvmName: String?
    package let descriptor: String?
    package let result: String
    package let parameters: [Parameter]
    package let typeParameters: [TypeParameter]
    package let contextParameters: [Parameter]
    package let receiver: String?
    package let isSuspend: Bool
    package var isInline = false
    package var isOperator = false
    package var isInfix = false
    package var valueOperatorParameterDescriptors: [String]?
    package var valueMemberParameterDescriptors: [String]?
    package var mangledMemberParameterDescriptors: [String]?
    package var mangledExtensionReceiverDescriptor: String?
    package var isGenericFinalGetter = false
    package var hasStableFinalParameters = false
    package var resultContainsFunctionType = false
    package var receiverContainsFunctionType = false

    package init(
        name: String, jvmName: String?, descriptor: String?, result: String,
        parameters: [Parameter], typeParameters: [TypeParameter], contextParameters: [Parameter],
        receiver: String?, isSuspend: Bool, isInline: Bool = false, isOperator: Bool = false,
        isInfix: Bool = false, valueOperatorParameterDescriptors: [String]? = nil,
        valueMemberParameterDescriptors: [String]? = nil, mangledMemberParameterDescriptors: [String]? = nil,
        mangledExtensionReceiverDescriptor: String? = nil, isGenericFinalGetter: Bool = false,
        hasStableFinalParameters: Bool = false, resultContainsFunctionType: Bool = false,
        receiverContainsFunctionType: Bool = false
    ) {
        self.name = name
        self.jvmName = jvmName
        self.descriptor = descriptor
        self.result = result
        self.parameters = parameters
        self.typeParameters = typeParameters
        self.contextParameters = contextParameters
        self.receiver = receiver
        self.isSuspend = isSuspend
        self.isInline = isInline
        self.isOperator = isOperator
        self.isInfix = isInfix
        self.valueOperatorParameterDescriptors = valueOperatorParameterDescriptors
        self.valueMemberParameterDescriptors = valueMemberParameterDescriptors
        self.mangledMemberParameterDescriptors = mangledMemberParameterDescriptors
        self.mangledExtensionReceiverDescriptor = mangledExtensionReceiverDescriptor
        self.isGenericFinalGetter = isGenericFinalGetter
        self.hasStableFinalParameters = hasStableFinalParameters
        self.resultContainsFunctionType = resultContainsFunctionType
        self.receiverContainsFunctionType = receiverContainsFunctionType
    }

    package var containsFunctionTypes: Bool {
        resultContainsFunctionType || receiverContainsFunctionType || parameters.contains(where: \.containsFunctionType)
    }
    package var leadingParameterCount: Int { contextParameters.count + (receiver == nil ? 0 : 1) }
}

package struct JVMKotlinValueConstructor {
    package let descriptor: String
    package let parameters: [JVMKotlinFunction.Parameter]
    package let visibility: String

    package init(descriptor: String, parameters: [JVMKotlinFunction.Parameter], visibility: String) {
        self.descriptor = descriptor
        self.parameters = parameters
        self.visibility = visibility
    }
}
