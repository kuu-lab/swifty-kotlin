@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CallableReflectionParameterPlanTests {
    @Test func parameterMetadataDoesNotReplaceLookalikeUserProperties() throws {
        let ctx = try kirContext(from: """
        package sample
        class KParameter(val index: Int, val name: String?, val isOptional: Boolean)
        fun check(value: KParameter): String = "${value.index}/${value.name}/${value.isOptional}"
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "check", in: module, interner: ctx.interner)
        #expect(!kirCalls(in: body).contains { ctx.interner.resolve($0.callee).hasPrefix("__kk_kparameter_") })
    }

    @Test
    func unboundReceiverAndContextParametersSelectSymbolsAndFlags() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 4,
            receiverCount: 1,
            contextParameterCount: 1,
            contextParameterSymbolCount: 2,
            valueParameterSymbolCount: 2,
            optionalFlags: [true, false],
            varargFlags: [false, true],
            isSetter: false,
            hasReceiverTargetInfo: true,
            receiverMatchesContext: false,
            isExtensionPropertyReceiver: false,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.nameSource) == [.none, .context, .value, .value])
        #expect(plans.map(\.nameIndex) == [nil, 1, 0, 1])
        #expect(plans.map(\.valueParameterIndex) == [nil, nil, 0, 1])
        #expect(plans.map(\.isOptional) == [false, false, true, false])
        #expect(plans.map(\.isVararg) == [false, false, false, true])
        #expect(plans.map(\.kind) == [0, 3, 2, 2])
    }

    @Test
    func setterFinalNameOverridesParameterSymbolAndReceiverKindUsesFacts() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 2,
            receiverCount: 1,
            contextParameterCount: 0,
            contextParameterSymbolCount: 0,
            valueParameterSymbolCount: 1,
            optionalFlags: [false],
            varargFlags: [false],
            isSetter: true,
            hasReceiverTargetInfo: true,
            receiverMatchesContext: true,
            isExtensionPropertyReceiver: true,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.nameSource) == [.none, .setter])
        #expect(plans.map(\.kind) == [3, 2])
        #expect(plans.map(\.valueParameterIndex) == [nil, 0])
    }

    @Test
    func receiverDefaultsToInstanceWhenTargetInfoIsUnavailable() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 1,
            receiverCount: 1,
            contextParameterCount: 0,
            contextParameterSymbolCount: 0,
            valueParameterSymbolCount: 0,
            optionalFlags: [],
            varargFlags: [],
            isSetter: false,
            hasReceiverTargetInfo: false,
            receiverMatchesContext: true,
            isExtensionPropertyReceiver: true,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.kind) == [0])
    }

    @Test
    func memberExtensionReceiversPrecedeContextsAndValueFlags() throws {
        let plans = try #require(CallableReflectionParameterPlanner.plan(
            parameterCount: 5,
            receiverCount: 2,
            contextParameterCount: 1,
            contextParameterSymbolCount: 2,
            valueParameterSymbolCount: 2,
            optionalFlags: [true, false],
            varargFlags: [false, true],
            isSetter: false,
            hasReceiverTargetInfo: true,
            receiverMatchesContext: false,
            isExtensionPropertyReceiver: false,
            receiverOwnerIsClassLike: true
        ))

        #expect(plans.map(\.nameSource) == [.none, .none, .context, .value, .value])
        #expect(plans.map(\.nameIndex) == [nil, nil, 1, 0, 1])
        #expect(plans.map(\.kind) == [0, 1, 3, 2, 2])
        #expect(plans.map(\.isOptional) == [false, false, false, true, false])
        #expect(plans.map(\.isVararg) == [false, false, false, false, true])
    }

    @Test
    func memberExtensionLayoutKeepsDefaultMaskIndicesInPhysicalABIOrder() {
        let layout = CallableReflectionArgumentLayout(
            parameterCount: 6, receiverCount: 2, contextParameterCount: 2, unboundMemberFunction: true
        )
        #expect(layout.publicOrder.map(\.abiIndex) == [0, 2, 3, 1, 4, 5])
        #expect(layout.abiOrder.map(\.publicIndex) == [0, 3, 1, 2, 4, 5])
        #expect(layout.abiOrder.map(\.valueParameterIndex) == [nil, nil, nil, nil, 0, 1])
    }

    @Test
    func nonExtensionContextMemberKeepsPublicAndPhysicalOrderEqual() {
        let layout = CallableReflectionArgumentLayout(
            parameterCount: 5, receiverCount: 1, contextParameterCount: 2, unboundMemberFunction: true
        )
        #expect(layout.publicOrder == layout.abiOrder)
        #expect(layout.abiOrder.map(\.valueParameterIndex) == [nil, nil, nil, 0, 1])
    }

    @Test
    func memberExtensionReflectionRegistrationPlacesContextBeforeExtensionReceiver() throws {
        let ctx = try kirContext(from: """
        class MemberExtensionHost {
            context(suffix: String)
            fun String.decorate(prefix: String = "", vararg suffixes: String) {}
        }
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let rows = findAllKIRFunctions(in: module).flatMap { function in
            function.body.compactMap { instruction -> [Int]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == "__kk_kparameter_create_typed",
                      arguments.count >= 5
                else { return nil }
                func integer(_ expression: KIRExprID) -> Int? {
                    for definition in function.body {
                        guard case let .constValue(result, .intLiteral(value)) = definition,
                              result == expression else { continue }
                        return Int(exactly: value)
                    }
                    return nil
                }
                guard let index = integer(arguments[0]),
                      let flags = integer(arguments[3]),
                      let kind = integer(arguments[4]) else { return nil }
                return [index, flags, kind]
            }
        }

        #expect(rows.contains([0, 0, 0]))
        #expect(rows.contains([1, 0, 3]))
        #expect(rows.contains([2, 0, 1]))
        #expect(rows.contains([3, 1, 2]))
        #expect(rows.contains([4, 2, 2]))
    }
}
