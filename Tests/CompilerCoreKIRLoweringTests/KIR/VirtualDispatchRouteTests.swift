#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite struct VirtualDispatchRouteTests {
    @Test(arguments: ["Job", "Deferred"])
    func opaqueCoroutineCompletionUsesDirectCall(receiverName: String) {
        let fixture = makeKIRDirectLoweringFixture()
        let jobName = ["kotlinx", "coroutines", "Job"]
        let job = defineSemanticSymbol(in: fixture, kind: .interface, fqName: jobName)
        let method = defineSemanticSymbol(in: fixture, kind: .function, fqName: jobName + ["invokeOnCompletion"])
        fixture.symbols.setParentSymbol(job, for: method)
        fixture.symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 1, instanceFieldCount: 0, instanceSizeWords: 1,
                vtableSlots: [method: 3], itableSlots: [:], superClass: nil
            ),
            for: job
        )

        let receiverSymbol: SymbolID
        if receiverName == "Job" {
            receiverSymbol = job
        } else {
            receiverSymbol = defineSemanticSymbol(
                in: fixture, kind: .interface, fqName: ["kotlinx", "coroutines", receiverName]
            )
            fixture.symbols.setDirectSupertypes([job], for: receiverSymbol)
        }
        let receiverType = fixture.types.make(
            .classType(ClassType(classSymbol: receiverSymbol, args: [], nullability: .nonNull))
        )
        let handlerType = fixture.types.make(
            .functionType(FunctionType(
                params: [fixture.types.makeNullable(fixture.types.anyType)],
                returnType: fixture.types.unitType, isSuspend: false, nullability: .nonNull
            ))
        )
        let parameter = defineSemanticSymbol(
            in: fixture, kind: .valueParameter, fqName: jobName + ["invokeOnCompletion", "handler"]
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [handlerType], returnType: fixture.types.unitType,
                valueParameterSymbols: [parameter]
            ),
            for: method
        )

        let range = makeRange()
        let callee = fixture.interner.intern("invokeOnCompletion")
        let receiver = appendTypedExpr(
            .nameRef(fixture.interner.intern("job"), range), type: receiverType, fixture: fixture
        )
        let handler = appendTypedExpr(
            .nameRef(fixture.interner.intern("handler"), range), type: handlerType, fixture: fixture
        )
        let args = [CallArgument(expr: handler)]
        let call = appendTypedExpr(
            .memberCall(receiver: receiver, callee: callee, typeArgs: [], args: args, range: range),
            type: fixture.types.unitType, fixture: fixture
        )
        fixture.bindings.bindCall(
            call,
            binding: CallBinding(chosenCallee: method, substitutedTypeArguments: [], parameterMapping: [0: 0])
        )

        var emit = KIRLoweringEmitContext()
        _ = fixture.driver.callLowerer.lowerMemberCallExpr(
            call, receiverExpr: receiver, calleeName: callee, args: args, shared: fixture.makeShared(), emit: &emit
        )

        #expect(emit.instructions.contains {
            if case let .call(symbol, _, _, _, _, _, _, _) = $0 { return symbol == method }
            return false
        })
        #expect(extractVirtualCallees(from: emit.instructions, interner: fixture.interner).isEmpty)
    }

    @Test func nominalCallsKeepVtableAndInterfaceCallsKeepDynamicItable() throws {
        let ctx = try kirContext(from: """
        open class Base {
            private fun hidden() = 1
            fun callHidden() = hidden()
            open fun member() = 2
        }

        class Derived : Base() {
            override fun member() = 3
        }

        interface Contract {
            fun member(): Int
        }

        fun throughBase(value: Base) = value.member()
        fun throughContract(value: Contract) = value.member()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let classBody = try findKIRFunctionBody(named: "throughBase", in: module, interner: ctx.interner)
        let interfaceBody = try findKIRFunctionBody(named: "throughContract", in: module, interner: ctx.interner)
        let privateBody = try findKIRFunctionBody(named: "callHidden", in: module, interner: ctx.interner)

        #expect(classBody.contains {
            if case .virtualCall(_, _, _, _, _, _, _, .vtable) = $0 { return true }
            return false
        })
        #expect(interfaceBody.contains {
            if case .virtualCall(_, _, _, _, _, _, _, .itableDynamic) = $0 { return true }
            return false
        })
        #expect(extractCallees(from: privateBody, interner: ctx.interner).contains("hidden"))
        #expect(extractVirtualCallees(from: privateBody, interner: ctx.interner).isEmpty)
    }
}
#endif
