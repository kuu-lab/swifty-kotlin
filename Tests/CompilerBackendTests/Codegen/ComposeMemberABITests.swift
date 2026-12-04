@testable import CompilerCore
import Testing

struct ComposeMemberABITests {
    @Test
    func changedMasksCrossTenSlotsIncludingTheExtensionReceiver() {
        #expect(matches(valueCount: 0, suffix: masks(1)))
        #expect(matches(valueCount: 9, suffix: masks(1)))
        #expect(!matches(valueCount: 9, suffix: masks(2)))
        #expect(!matches(valueCount: 10, suffix: masks(1)))
        #expect(matches(valueCount: 10, suffix: masks(2)))
        #expect(!matches(valueCount: 9, hasReceiver: true, suffix: masks(1)))
        #expect(matches(valueCount: 9, hasReceiver: true, suffix: masks(2)))
        #expect(matches(valueCount: 19, suffix: masks(2)))
        #expect(matches(valueCount: 20, suffix: masks(3)))
    }

    @Test
    func defaultMasksCrossThirtyOneValueParametersExcludingTheExtensionReceiver() {
        #expect(matches(valueCount: 30, hasDefault: true, suffix: masks(5)))
        #expect(matches(valueCount: 31, hasReceiver: true, hasDefault: true, suffix: masks(5)))
        #expect(!matches(valueCount: 31, hasReceiver: true, hasDefault: true, suffix: masks(6)))
        #expect(!matches(valueCount: 32, hasDefault: true, suffix: masks(5)))
        #expect(matches(valueCount: 32, hasDefault: true, suffix: masks(6)))
        #expect(matches(valueCount: 32, suffix: masks(4)))
        #expect(!matches(valueCount: 32, suffix: masks(6)))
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
