@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func virtualCallPlanUsesFullTypeIDSlotAndArgumentCount() {
        let lazyID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.Lazy")
        typealias Plan = LeanWasmVirtualCallPlanner.Plan

        func plan(_ dispatch: KIRDispatchKind, arguments: Int = 0) -> Plan? {
            LeanWasmVirtualCallPlanner.plan(dispatch, argumentCount: arguments, lazyTypeID: lazyID)
        }

        #expect(plan(.vtable(slot: 7)) == .vtable(slot: 7))
        #expect(plan(.itable(interfaceSlot: 9, methodSlot: 1)) == .fixedItable(interfaceSlot: 9, methodSlot: 1))
        let isInitialized = KIRDispatchKind.itableDynamic(interfaceTypeID: lazyID, methodSlot: 0)
        let value = KIRDispatchKind.itableDynamic(interfaceTypeID: lazyID, methodSlot: 1)
        #expect(plan(isInitialized) == .lazyHelper("kk_lazy_is_initialized"))
        #expect(plan(value) == .lazyHelper("kk_lazy_get_value"))
        #expect(plan(.itableDynamic(interfaceTypeID: lazyID, methodSlot: -1)) == .lazyHelper("kk_lazy_get_value"))
        #expect(plan(.itableDynamic(interfaceTypeID: lazyID, methodSlot: 2))
            == .dynamicItable(interfaceTypeID: lazyID, methodSlot: 2))
        #expect(plan(isInitialized, arguments: 1 << 32) == .dynamicItable(interfaceTypeID: lazyID, methodSlot: 0))
        let otherID = lazyID ^ (1 << 40)
        #expect(plan(.itableDynamic(interfaceTypeID: otherID, methodSlot: 0))
            == .dynamicItable(interfaceTypeID: otherID, methodSlot: 0))
    }

    @Test(arguments: [false, true], [false, true])
    func virtualCallItableUsesReceiverAndArgumentOrTraps(dynamic: Bool, registersMethod: Bool) throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let targetSymbol = SymbolID(rawValue: 2)
        let receiverSymbol = SymbolID(rawValue: 3)
        let argSymbol = SymbolID(rawValue: 4)
        let typeID = Int64(1) << 44
        let interfaceSlot = 3
        let methodSlot = 2
        let argument = arena.appendExpr(.symbolRef(argSymbol))
        let target = makeFunction(
            symbol: targetSymbol,
            name: "target",
            params: [
                KIRParameter(symbol: receiverSymbol, type: TypeID(rawValue: 0)),
                KIRParameter(symbol: argSymbol, type: TypeID(rawValue: 0)),
            ],
            body: [.returnValue(argument)]
        )
        let receiver = arena.appendExpr(.unit)
        let nominalID = arena.appendExpr(.intLiteral(typeID))
        let interfaceIndex = arena.appendExpr(.intLiteral(Int64(interfaceSlot)))
        let methodIndex = arena.appendExpr(.intLiteral(Int64(methodSlot)))
        let targetRef = arena.appendExpr(.symbolRef(targetSymbol))
        let result = arena.appendExpr(.unit)
        let text = arena.appendExpr(.unit)
        var body: [KIRInstruction] = [
            .call(callee: interner.intern("kk_object_new"),
                  arguments: [arena.appendExpr(.intLiteral(3)), arena.appendExpr(.intLiteral(100))],
                  result: receiver, canThrow: false),
            .call(callee: interner.intern("kk_object_register_itable_iface"),
                  arguments: [receiver, nominalID, interfaceIndex],
                  result: nil, canThrow: false),
        ]
        if registersMethod {
            body.append(.call(callee: interner.intern("kk_object_register_itable_method"),
                              arguments: [receiver, interfaceIndex, methodIndex, targetRef],
                              result: nil, canThrow: false))
        }
        let dispatch: KIRDispatchKind = dynamic
            ? .itableDynamic(interfaceTypeID: typeID, methodSlot: methodSlot)
            : .itable(interfaceSlot: interfaceSlot, methodSlot: methodSlot)
        body += [
            .virtualCall(symbol: targetSymbol, callee: interner.intern("target"),
                         receiver: receiver, arguments: [arena.appendExpr(.intLiteral(42))],
                         result: result, canThrow: false, thrownResult: nil, dispatch: dispatch),
            .call(callee: interner.intern("kk_any_to_string"), arguments: [result], result: text, canThrow: false),
            println(interner.intern("__kk_println_raw"), text),
            .returnUnit,
        ]
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(
                fileID: FileID(rawValue: 0),
                decls: [arena.appendDecl(.function(main)), arena.appendDecl(.function(target))]
            )],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        if registersMethod {
            #expect(run.status == 0)
            #expect(run.stdout == "42\n")
        } else {
            #expect(run.status != 0)
            #expect(run.stderr.contains("RuntimeError: unreachable"))
            #expect(run.stdout.isEmpty)
        }
    }

    @Test
    func virtualCallLazyUsesHelpersWithoutAnItable() throws {
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let initializeSymbol = SymbolID(rawValue: 2)
        let initializer = makeFunction(
            symbol: initializeSymbol, name: "initialize", params: [],
            body: [.returnValue(arena.appendExpr(.intLiteral(7)))]
        )
        let lazyID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.Lazy")
        let receiver = arena.appendExpr(.unit)
        let zero = arena.appendExpr(.intLiteral(0))
        var body: [KIRInstruction] = [
            .call(callee: interner.intern("kk_object_new"),
                  arguments: [arena.appendExpr(.intLiteral(7)),
                              arena.appendExpr(.intLiteral(WasmRuntimeHelpers.stableNominalTypeID("kotlin.LazyImpl")))],
                  result: receiver, canThrow: false),
            .call(callee: interner.intern("kk_lazy_new"),
                  arguments: [receiver, arena.appendExpr(.symbolRef(initializeSymbol)), zero, zero, zero, zero],
                  result: nil, canThrow: false),
        ]
        for (name, slot) in [("isInitialized", 0), ("value", 1), ("isInitialized", 0)] {
            let result = arena.appendExpr(.unit)
            let text = arena.appendExpr(.unit)
            body += [
                .virtualCall(symbol: nil, callee: interner.intern(name), receiver: receiver, arguments: [],
                             result: result, canThrow: false, thrownResult: nil,
                             dispatch: .itableDynamic(interfaceTypeID: lazyID, methodSlot: slot)),
                .call(callee: interner.intern("kk_any_to_string"), arguments: [result], result: text, canThrow: false),
                println(interner.intern("__kk_println_raw"), text),
            ]
        }
        body.append(.returnUnit)
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: body)
        let module = KIRModule(
            files: [KIRFile(
                fileID: FileID(rawValue: 0),
                decls: [arena.appendDecl(.function(main)), arena.appendDecl(.function(initializer))]
            )],
            arena: arena
        )
        let run = try #require(runUnderNode(try emit(module, entry: mainSymbol)))
        #expect(run.status == 0)
        #expect(run.stdout == "0\n7\n1\n")
    }
}
