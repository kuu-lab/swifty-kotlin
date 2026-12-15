import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("Property reference interface registration")
struct PropertyReferenceInterfaceRegistrationLeanTests {
    private typealias Route = LeanPropertyReferenceInterfaceRegistrationPlanner.Route

    private func legacyRoute(
        methodName: String,
        setterAvailable: Bool,
        implementationReturnsString: Bool,
        interfaceSignatureAvailable: Bool
    ) -> Route {
        switch methodName {
        case "get", "invoke":
            implementationReturnsString && interfaceSignatureAvailable
                ? .getterErasedStringBridge
                : .getterItableBridge
        case "set":
            setterAvailable ? .setterItableBridge : .omitted
        case "getDelegate":
            .getDelegateItableBridge
        default:
            .omitted
        }
    }

    @Test("Lean route matches the existing registration and bridge rules")
    func routeParity() {
        for methodName in ["other", "get", "invoke", "set", "getDelegate"] {
            for setterAvailable in [false, true] {
                for implementationReturnsString in [false, true] {
                    for interfaceSignatureAvailable in [false, true] {
                        let expected = legacyRoute(
                            methodName: methodName,
                            setterAvailable: setterAvailable,
                            implementationReturnsString: implementationReturnsString,
                            interfaceSignatureAvailable: interfaceSignatureAvailable
                        )
                        let actual = LeanPropertyReferenceInterfaceRegistrationPlanner.route(
                            methodName: methodName,
                            setterAvailable: setterAvailable,
                            implementationReturnsString: implementationReturnsString,
                            interfaceSignatureAvailable: interfaceSignatureAvailable
                        )
                        #expect(
                            actual == expected,
                            "\(methodName), setter=\(setterAvailable), String=\(implementationReturnsString), signature=\(interfaceSignatureAvailable)"
                        )
                    }
                }
            }
        }
    }

    @Test("Generic String property references emit erased and standard itable bridges")
    func emittedBridgeRoutes() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KMutableProperty0
        import kotlin.reflect.KProperty0

        class Holder(var value: String)

        fun readOnly(holder: Holder): KProperty0<String> = holder::value
        fun mutable(holder: Holder): KMutableProperty0<String> = holder::value
        """, includeStdlib: true)
        try runToLowering(ctx)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let registeredBridgeNames = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> String? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_object_register_itable_method",
                      let functionExpression = arguments.last,
                      case let .symbolRef(symbol) = module.arena.expr(functionExpression),
                      let registered = module.arena.function(for: symbol)
                else { return nil }
                return ctx.interner.resolve(registered.name)
            }
        }

        #expect(
            registeredBridgeNames.contains { $0.hasPrefix("kk_kproperty_string_bridge_") },
            "Expected the String-returning generic property getter bridge, got: \(registeredBridgeNames)"
        )
        #expect(
            registeredBridgeNames.contains { $0.hasPrefix("kk_itable_bridge_") },
            "Expected a standard itable bridge for the mutable property methods, got: \(registeredBridgeNames)"
        )
        let erasedBridges = findAllKIRFunctions(in: module).filter {
            ctx.interner.resolve($0.name).hasPrefix("kk_kproperty_string_bridge_")
        }
        #expect(!erasedBridges.isEmpty)
        #expect(erasedBridges.allSatisfy { $0.returnType == sema.types.anyType })
    }
}
