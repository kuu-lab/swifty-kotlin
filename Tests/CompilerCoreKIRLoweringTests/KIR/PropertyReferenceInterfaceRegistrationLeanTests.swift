import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite("Property reference interface registration")
struct PropertyReferenceInterfaceRegistrationLeanTests {
    @Test("Generic String property references emit erased and standard itable bridges")
    func emittedBridgeRoutes() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KMutableProperty0
        import kotlin.reflect.KProperty0

        class Holder(var value: String)

        fun readOnly(holder: Holder): KProperty0<String> = holder::value
        fun mutable(holder: Holder): KMutableProperty0<String> = holder::value
        """, includeStdlib: false)
        try runToLowering(ctx)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        func registeredImplementations(in name: String) throws -> [KIRFunction] {
            let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
            return kirCalls(to: .registerITableMethod, in: function.body, interner: ctx.interner).compactMap { call in
                guard call.arguments.count == 4,
                      let functionExpression = call.arguments.last,
                      case let .symbolRef(symbol) = module.arena.expr(functionExpression)
                else { return nil }
                return module.arena.function(for: symbol)
            }
        }

        func forwardsStringAsErasedValue(_ bridge: KIRFunction) -> Bool {
            guard bridge.returnType == sema.types.anyType else { return false }
            let calls = kirCalls(in: bridge.body)
            return calls.contains { call in
                guard let symbol = call.symbol, let implementation = module.arena.function(for: symbol),
                      case .stringStruct = sema.types.kind(of: implementation.returnType),
                      let result = call.result
                else { return false }
                // ABI lowering may add a unary packing conversion before the return.
                return bridge.body.contains(.returnValue(result)) || calls.contains { conversion in
                    guard conversion.index > call.index, conversion.arguments == [result],
                          let packed = conversion.result
                    else { return false }
                    return bridge.body.contains(.returnValue(packed))
                }
            }
        }

        func forwardsToSetter(_ bridge: KIRFunction) -> Bool {
            bridge.params.count == 2 && kirCalls(in: bridge.body).contains { call in
                call.arguments.count == 2
                    && call.symbol.flatMap { sema.symbols.name(of: $0) } == ctx.interner.intern("set")
            }
        }

        let readOnly = try registeredImplementations(in: "readOnly")
        let mutable = try registeredImplementations(in: "mutable")
        #expect(readOnly.contains(where: forwardsStringAsErasedValue))
        #expect(mutable.contains(where: forwardsStringAsErasedValue))
        #expect(!readOnly.contains(where: forwardsToSetter))
        #expect(mutable.contains(where: forwardsToSetter), "Expected a registered mutable setter bridge")
    }
}
