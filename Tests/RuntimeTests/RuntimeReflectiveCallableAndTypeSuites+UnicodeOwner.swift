@testable import Runtime
import Testing

extension RuntimeCallableInvocationTests {
    @Test func accessorDescriptionsPreserveUnicodeOwnerBoundary() throws {
        let cases: [(name: String, descriptionName: String, prefix: String)] = [
            ("w", "Owner.w", "Owner."),
            ("\u{0301}x", "Owner.\u{0301}x", "Owner."),
            ("\u{0301}", "Owner.\u{0301}", "Owner."),
            ("\u{200D}", "Owner.\u{200D}", "Owner."),
            ("\u{FE0F}", "Owner.\u{FE0F}", "Owner."),
            ("é", "Owner.e\u{0301}", "Owner."),
            ("e\u{0301}", "Outer.Inner.é", "Outer.Inner."),
            ("w", "w", ""),
            ("w", "kotlin.String.w", "kotlin.String."),
            ("w", "Other.x", ""),
            (".x", "Owner..x", "Owner."),
        ]
        let bridge: @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int = { _, _, _, thrown in
            thrown?.pointee = 0
            return kk_box_int(7)
        }
        let bridgeRaw = unsafeBitCast(bridge, to: Int.self)
        func list(_ elements: [Int]) -> Int { registerRuntimeObject(RuntimeListBox(elements: elements)) }
        let type = runtimeMakeStringRaw("kotlin.Int")
        for (name, descriptionName, prefix) in cases {
            let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 0, closureRaw: 0, arity: 1))
            let property = kk_callable_ref_tag_kproperty(raw, runtimeMakeStringRaw(name), type, 1)
            let receiver = __kk_kparameter_create_typed(0, runtimeNullSentinelInt, runtimeMakeStringRaw("Owner"), 0, 0, 0, 41)
            let setterReceiver = __kk_kparameter_create_typed(0, runtimeNullSentinelInt, runtimeMakeStringRaw("Owner"), 0, 0, 0, 42)
            let value = __kk_kparameter_create_typed(1, runtimeNullSentinelInt, type, 0, 2, 0, 42)
            _ = __kk_kcallable_register(property, bridgeRaw, 0, list([receiver]), list([]), 65, 0, bridgeRaw, list([setterReceiver, value]))
            __kk_function_set_description(property, runtimeMakeStringRaw("var \(descriptionName): kotlin.Int"), 0)
            for (slot, description) in [
                (9, "fun \(prefix)`<get-\(name)>`(): kotlin.Int"),
                (10, "fun \(prefix)`<set-\(name)>`(kotlin.Int): kotlin.Unit"),
            ] {
                let accessor = __kk_kcallable_get_metadata(property, slot)
                #expect(accessor == __kk_kcallable_get_metadata(property, slot))
                let parameters = try #require(runtimeReflectionObject(from: __kk_kcallable_get_metadata(accessor, 0), as: RuntimeListBox.self))
                let first = try #require(parameters.elements.first)
                let box = try #require(runtimeKParameterBox(from: first))
                #expect(runtimeFunctionDescription(accessor) == description)
                #expect(runtimeKParameterToString(box) == "instance parameter of \(description)")
            }
        }
    }
}
