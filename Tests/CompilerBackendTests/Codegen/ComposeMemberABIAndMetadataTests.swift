@testable import CompilerCore
import Testing

struct ComposeMemberABITests {
    @Test
    func changedMasksCrossTenSlotsIncludingTheExtensionReceiver() {
        #expect(!matches(valueCount: 9, hasReceiver: true, suffix: masks(1)))
        #expect(matches(valueCount: 9, hasReceiver: true, suffix: masks(2)))
    }

    @Test
    func defaultMasksCrossThirtyOneValueParametersExcludingTheExtensionReceiver() {
        #expect(matches(valueCount: 31, hasReceiver: true, hasDefault: true, suffix: masks(5)))
        #expect(!matches(valueCount: 31, hasReceiver: true, hasDefault: true, suffix: masks(6)))
        #expect(matches(valueCount: 32, suffix: masks(4)))
    }

    @Test
    func rejectsIneligibleMethodsAndMalformedHiddenParameters() {
        #expect(!matches(valueCount: 1, isStatic: true, suffix: masks(1)))
        #expect(!matches(valueCount: 1, isSuspend: true, suffix: masks(1)))
        #expect(!matches(valueCount: 1, annotated: false, suffix: masks(1)))
        #expect(!matches(valueCount: 1, suffix: []))
        #expect(!matches(valueCount: 1, suffix: [.int]))
        #expect(!matches(valueCount: 1, suffix: [.int, .int]))
        #expect(!matches(valueCount: 1, suffix: [.int, JVMCompose.composerType, .int]))
        #expect(!matches(valueCount: 1, suffix: masks(0)))
        #expect(!matches(valueCount: 1, suffix: [JVMCompose.composerType, .long]))
        #expect(!matches(valueCount: 1, hasDefault: true, suffix: [JVMCompose.composerType, .int, .long]))
    }

    private func masks(_ count: Int) -> [JVMValueType] {
        [JVMCompose.composerType] + Array(repeating: .int, count: count)
    }

    private func matches(
        valueCount: Int,
        hasReceiver: Bool = false,
        hasDefault: Bool = false,
        isStatic: Bool = false,
        isSuspend: Bool = false,
        annotated: Bool = true,
        suffix: [JVMValueType]
    ) -> Bool {
        let int = JVMKotlinType.named("kotlin/Int", [], nullable: false)
        let function = JVMKotlinFunctionInfo(
            name: "render", jvmName: "render", descriptor: nil, flags: 6 | (isSuspend ? 1 << 13 : 0),
            typeParameters: [], receiver: hasReceiver ? int : nil,
            parameters: (0 ..< valueCount).map {
                JVMKotlinParameterInfo(name: "arg\($0)", type: int, varargType: nil, hasDefault: hasDefault && $0 == 0)
            },
            result: .named("kotlin/Unit", [], nullable: false)
        )
        let index = JVMClasspathIndex()
        let parameterCount = index.kotlinFunctionParameterCount(function)
        var parameters = Array(repeating: JVMValueType.int, count: valueCount + (hasReceiver ? 1 : 0))
        if isSuspend {
            parameters.append(.reference("kotlin/coroutines/Continuation", nullable: false))
        }
        parameters += suffix
        var method = JVMForeignMethod(
            owner: "sample/Scope", name: "render", descriptor: "(" + parameters.map(\.descriptor).joined() + ")V",
            parameters: parameters, result: .unit, isStatic: isStatic, isInterface: false, isAbstract: false
        )
        if annotated {
            method.annotations = [.init(descriptor: "Landroidx/compose/runtime/Composable;", visible: false)]
        }
        return index.isComposeMemberABI(method, function: function, parameterCount: parameterCount)
    }
}

#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func composeMetadataRequiresTheAnnotatedClassfileEntryPoint() {
        let parameters: [JVMValueType] = [.int, JVMCompose.composerType, .int, .int]
        let descriptor = "(ILandroidx/compose/runtime/Composer;II)V"
        let function = JVMKotlinFunction(
            name: "Content", jvmName: nil, descriptor: descriptor, result: "kotlin.Unit",
            parameters: [.init(name: "size", sourceType: "kotlin.Int", isVararg: false, hasDefaultValue: true)],
            typeParameters: [], contextParameters: [], receiver: nil, isSuspend: false
        )
        var method = JVMForeignMethod(
            owner: "sample/ContentKt", name: "Content", descriptor: descriptor,
            parameters: parameters, result: .unit, isStatic: true, isInterface: false, isAbstract: false
        )
        #expect(method.composeABI(for: function) == nil)
        method.annotations = [JVMAnnotation(descriptor: "Landroidx/compose/runtime/Composable;", visible: false)]
        #expect(method.composeABI(for: function)?.changes == 1)
        #expect(method.composeABI(for: function)?.defaults == 1)
    }

    @Test
    func composeCompanionExtensionPropertyGetterAcceptsHiddenComposerABI() {
        let companion = JVMValueType.reference("androidx/compose/foundation/layout/WindowInsets$Companion", nullable: false)
        let insets = JVMValueType.reference("androidx/compose/foundation/layout/WindowInsets", nullable: false)
        let descriptor = "(Landroidx/compose/foundation/layout/WindowInsets$Companion;Landroidx/compose/runtime/Composer;I)Landroidx/compose/foundation/layout/WindowInsets;"
        let property = JVMKotlinTopLevelProperty(
            name: "statusBars",
            receiver: "androidx.compose.foundation.layout.WindowInsets.Companion",
            result: "androidx.compose.foundation.layout.WindowInsets",
            getterName: "getStatusBars",
            getterDescriptor: descriptor
        )
        let composable = [JVMAnnotation(descriptor: "Landroidx/compose/runtime/Composable;", visible: false)]

        func getter(_ parameters: [JVMValueType], annotations: [JVMAnnotation]) -> JVMForeignMethod {
            var method = JVMForeignMethod(
                owner: "androidx/compose/foundation/layout/WindowInsets_androidKt",
                name: "getStatusBars",
                descriptor: descriptor,
                parameters: parameters,
                result: insets,
                isStatic: true,
                isInterface: false,
                isAbstract: false
            )
            method.annotations = annotations
            return method
        }

        #expect(JVMClassReader.matchesTopLevelPropertyGetter(
            getter([companion, JVMCompose.composerType, .int], annotations: composable),
            property: property
        ))
        #expect(!JVMClassReader.matchesTopLevelPropertyGetter(
            getter([companion, JVMCompose.composerType, .int], annotations: []),
            property: property
        ))
        #expect(!JVMClassReader.matchesTopLevelPropertyGetter(
            getter([companion, JVMCompose.composerType, .long], annotations: composable),
            property: property
        ))
    }
}
#endif
