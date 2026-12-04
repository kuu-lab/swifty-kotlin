@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspendObjectEntryLoweringTests {
    @Test
    func registersThunksAfterMatchingSlotsWithUnambiguousTypes() throws {
        let context = try kirContext(from: """
        suspend fun direct(value: Int): Int = value
        suspend fun bridged(value: Int): Int = value
        fun register() {}
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let interner = context.interner
        let direct = try findKIRFunction(named: "direct", in: module, interner: interner)
        let bridged = try findKIRFunction(named: "bridged", in: module, interner: interner)
        let register = try findKIRFunction(named: "register", in: module, interner: interner)
        let suspendInterface = try #require(sema.types.suspendFunctionNInterfaceSymbols[1])
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(
            symbol: suspendInterface, sema: sema, interner: interner
        )
        let otherTypeID = typeID ^ 1
        let intType = sema.types.make(.primitive(.int, .nonNull))
        let arena = module.arena
        let bridgeName = interner.intern("kk_itable_bridge_0_\(bridged.symbol.rawValue)_0")
        let bridge = sema.symbols.define(
            kind: .function, name: bridgeName, fqName: [bridgeName],
            declSite: nil, visibility: .private, flags: [.synthetic]
        )
        _ = arena.appendDecl(.function(KIRFunction(
            symbol: bridge, name: bridgeName, params: [], returnType: sema.types.unitType,
            body: [.returnUnit], isSuspend: false, isInline: false
        )))

        let object = arena.appendTemporary()
        let otherObject = arena.appendTemporary()
        let slotA = arena.appendTemporary()
        let slotB = arena.appendTemporary()
        let slotConflict = arena.appendTemporary()
        let slotJoin = arena.appendTemporary()
        let slotUnknown = arena.appendTemporary()
        let seed = arena.appendTemporary(type: intType)
        let cycleA = arena.appendTemporary(type: intType)
        let cycleB = arena.appendTemporary(type: intType)
        let overwritten = arena.appendTemporary(type: intType)
        let conflictingAlias = arena.appendTemporary(type: intType)
        let other = arena.appendTemporary(type: intType)
        let joined = arena.appendTemporary(type: intType)
        let unknown = arena.appendTemporary(type: intType)
        let zero = arena.appendExpr(.intLiteral(0), type: intType)
        let directRef = arena.appendExpr(.symbolRef(direct.symbol), type: intType)
        let bridgeRef = arena.appendExpr(.symbolRef(bridge), type: intType)
        let ifaceCallee = interner.intern("kk_object_register_itable_iface")
        let methodCallee = interner.intern("kk_object_register_itable_method")

        func iface(_ type: KIRExprID, _ slot: KIRExprID, object receiver: KIRExprID? = nil) -> KIRInstruction {
            .call(callee: ifaceCallee, arguments: [receiver ?? object, type, slot], result: nil, canThrow: false)
        }
        func method(_ slot: KIRExprID, _ implementation: KIRExprID, object receiver: KIRExprID? = nil) -> KIRInstruction {
            .call(callee: methodCallee, arguments: [receiver ?? object, slot, zero, implementation], result: nil, canThrow: false)
        }

        let body: [KIRInstruction] = [
            .constValue(result: directRef, value: .symbolRef(direct.symbol)),
            .constValue(result: bridgeRef, value: .symbolRef(bridge)),
            method(slotA, directRef),
            iface(cycleA, slotA),
            iface(conflictingAlias, slotConflict),
            iface(joined, slotJoin),
            iface(unknown, slotUnknown),
            iface(cycleB, slotB, object: otherObject),
            method(slotB, bridgeRef, object: otherObject),
            method(slotConflict, directRef),
            method(slotA, directRef),
            method(slotJoin, bridgeRef),
            method(slotUnknown, bridgeRef),
            .copy(from: cycleB, to: cycleA),
            .copy(from: cycleA, to: cycleB),
            .copy(from: seed, to: cycleA),
            .copy(from: overwritten, to: conflictingAlias),
            .copy(from: cycleB, to: joined),
            .copy(from: other, to: joined),
            .copy(from: unknown, to: unknown),
            .constValue(result: seed, value: .intLiteral(typeID)),
            .constValue(result: seed, value: .intLiteral(typeID)),
            .constValue(result: other, value: .intLiteral(otherTypeID)),
            .constValue(result: overwritten, value: .intLiteral(typeID)),
            .constValue(result: overwritten, value: .intLiteral(otherTypeID)),
            .constValue(result: overwritten, value: .intLiteral(typeID)),
            .returnUnit,
        ]
        arena.transformFunctions { function in
            guard function.symbol == register.symbol else { return function }
            var updated = function
            updated.replaceBody(body, locations: Array(repeating: nil, count: body.count))
            return updated
        }
        try CoroutineLoweringPass().run(module: module, ctx: makeKIRContext(from: context))

        let lowered = try #require(arena.function(for: register.symbol))
        let methodArguments = lowered.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                  callee == methodCallee else { return nil }
            return arguments
        }
        #expect(methodArguments.map { $0[1] } == [
            slotA, slotB, slotB, slotConflict, slotA, slotA, slotJoin, slotUnknown,
        ])
        let thunkCalls = methodArguments.filter {
            arena.expr($0[2]) == .intLiteral(Int64(UInt32.max))
        }
        #expect(thunkCalls.map { $0[0] } == [otherObject, object])
        #expect(thunkCalls.map { $0[1] } == [slotB, slotA])
        let thunkNames = thunkCalls.compactMap { arguments -> String? in
            guard case let .symbolRef(symbol)? = arena.expr(arguments[3]),
                  let thunk = arena.function(for: symbol) else { return nil }
            return interner.resolve(thunk.name)
        }
        #expect(thunkNames == ["kk_launcher_thunk_bridged", "kk_launcher_thunk_direct"])
    }
}
