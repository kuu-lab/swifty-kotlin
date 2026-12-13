@testable import CompilerCore
import Testing

struct ComposeCallbackCarriersTests {
    @Test
    func memberSkipsContextAndExtensionReceiverAndBoxesUnit() {
        let boxedUnit = JVMValueType.reference("kotlin/Unit", nullable: false)
        let physical: [JVMValueType] = [carrier("0"), .string, boxedUnit, carrier("2")]
        let logical: [JVMValueType] = [carrier("0"), .string, .unit, carrier("0")]
        let descriptor = "(" + physical.map(\.descriptor).joined() + ")V"
        var method = JVMForeignMethod(
            owner: "fixture/Renderer", name: "render", descriptor: descriptor,
            parameters: physical, result: .unit, isStatic: false, isInterface: true, isAbstract: true
        )
        method.kotlinFunction = JVMKotlinFunction(
            name: "render", jvmName: nil, descriptor: descriptor, result: "kotlin.Unit",
            parameters: [
                .init(name: "marker", sourceType: "kotlin.Unit", isVararg: false, hasDefaultValue: false),
                .init(name: "content", sourceType: "@androidx.compose.runtime.Composable () -> kotlin.Unit",
                      isVararg: false, hasDefaultValue: false),
            ],
            typeParameters: [],
            contextParameters: [
                .init(name: "context", sourceType: "() -> kotlin.Unit", isVararg: false, hasDefaultValue: false),
            ],
            receiver: "kotlin.String", isSuspend: false
        )

        #expect(method.matchesComposeCallbackMember(parameters: logical, names: ["marker", "content"]))
        #expect(!method.matchesComposeCallbackMember(
            parameters: [carrier("2"), .string, .unit, carrier("0")], names: ["marker", "content"]
        ))
        #expect(!method.matchesComposeCallbackMember(
            parameters: [carrier("0"), .string, .int, carrier("0")], names: ["marker", "content"]
        ))
    }

    @Test
    func classpathReturnsComposableValueParameterIndices() {
        let owner = "fixture/Renderer"
        let descriptor = "(Lkotlin/Unit;Lkotlin/jvm/functions/Function2;Lkotlin/jvm/functions/Function1;)V"
        let method = JVMForeignMethod(
            owner: owner, name: "render", descriptor: descriptor,
            parameters: [.reference("kotlin/Unit", nullable: false), carrier("2"), carrier("1")],
            result: .unit, isStatic: false, isInterface: true, isAbstract: true
        )
        let unit = JVMKotlinType.named("kotlin/Unit", [], nullable: false)
        let callback = JVMKotlinType.function([], unit, receiver: nil, nullable: false, isComposable: true)
        let plain = JVMKotlinType.function([unit], unit, receiver: nil, nullable: false)
        let function = JVMKotlinFunctionInfo(
            name: "render", jvmName: "render", descriptor: descriptor, flags: 6, typeParameters: [], receiver: nil,
            parameters: [
                .init(name: "marker", type: unit, varargType: nil, hasDefault: false),
                .init(name: "content", type: callback, varargType: nil, hasDefault: false),
                .init(name: "plain", type: plain, varargType: nil, hasDefault: false),
            ],
            result: unit
        )
        let index = JVMClasspathIndex()
        index.classes[owner] = JVMClassInfo(
            name: owner, flags: 0x0200, superclass: "java/lang/Object", interfaces: [], methods: [method]
        )
        index.kotlinMetadataByClass[owner] = JVMKotlinClassMetadata(
            classFlags: 0, companion: nil, typeParameters: [], functions: [function],
            properties: [], typeAliases: [], isPackage: false
        )

        #expect(index.composeCallbackParameters(method, descriptorTypes: [.unit, carrier("0"), carrier("1")]) == [1])
        #expect(index.composeCallbackParameters(method, descriptorTypes: [.unit, carrier("2"), carrier("1")]) == nil)
        #expect(index.composeCallbackParameters(method, descriptorTypes: [.unit, carrier("0"), carrier("0")]) == nil)
    }

    @Test(arguments: [
        ("", "2"), ("N", "2"), ("-1", "1"), ("+1", "3"), ("01", "3"), ("21", "23"),
        ("9223372036854775807", "9223372036854775809"), ("9223372036854775808", "9223372036854775810"),
    ])
    func rejectsInvalidLogicalCallbackArity(_ logical: String, _ physical: String) {
        #expect(!LeanParser.matchesComposeCallbackCarriers(
            physical: [carrier(physical)], logical: [carrier(logical)], callbacks: [0], leadingParameterCount: 0
        ))
    }

    @Test
    func acceptsMaximumNumberedCarrierAndRejectsOutOfBoundsCallbackIndex() {
        let physical = [carrier("22")]
        let logical = [carrier("20")]
        #expect(LeanParser.matchesComposeCallbackCarriers(
            physical: physical, logical: logical, callbacks: [0], leadingParameterCount: 0
        ))
        #expect(!LeanParser.matchesComposeCallbackCarriers(
            physical: physical, logical: logical, callbacks: [0, 1], leadingParameterCount: 0
        ))
        #expect(!LeanParser.matchesComposeCallbackCarriers(
            physical: physical, logical: logical, callbacks: [0], leadingParameterCount: 1
        ))
    }

    private func carrier(_ suffix: String) -> JVMValueType {
        .reference("kotlin/jvm/functions/Function" + suffix, nullable: false)
    }
}
