#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct DelegateHandleStoragePlanLeanMigrationTests {
    @Test
    func leanPlanMatchesTheReferenceAcrossOwnerAndReceiverCombinations() throws {
        let ownerKinds: [UInt64] = [
            DelegateHandleOwnerKind.topLevel.rawValue,
            DelegateHandleOwnerKind.classOwner.rawValue,
            DelegateHandleOwnerKind.interfaceOwner.rawValue,
            DelegateHandleOwnerKind.objectOwner.rawValue,
            DelegateHandleOwnerKind.enumClassOwner.rawValue,
            DelegateHandleOwnerKind.other.rawValue,
        ]
        let flags = [false, true]
        var inputs: [DelegateHandleStoragePlanInput] = []
        for ownerKind in ownerKinds {
            for isObjectLiteralProperty in flags {
                for hasFieldOffset in flags {
                    for hasDispatchReceiver in flags {
                        for hasImplicitReceiver in flags {
                            for hasEnumStorageName in flags {
                                inputs.append(DelegateHandleStoragePlanInput(
                                    ownerKind: ownerKind,
                                    isObjectLiteralProperty: isObjectLiteralProperty,
                                    hasFieldOffset: hasFieldOffset,
                                    hasDispatchReceiver: hasDispatchReceiver,
                                    hasImplicitReceiver: hasImplicitReceiver,
                                    hasEnumStorageName: hasEnumStorageName
                                ))
                            }
                        }
                    }
                }
            }
        }

        let plans = try #require(LeanParser.delegateHandleStoragePlans(inputs))
        #expect(plans.count == inputs.count)
        for (input, plan) in zip(inputs, plans) {
            #expect(plan == referencePlan(input), "input: \(input), plan: \(plan)")
        }
    }

    @Test
    func memberAndGlobalAccessorsUseTheSelectedKIRStorageRoute() throws {
        let context = try kirContext(from: """
        class Delegate {
            var current: Int = 0
            operator fun getValue(thisRef: Any?, property: Any?): Int = current
            operator fun setValue(thisRef: Any?, property: Any?, value: Int) { current = value }
        }
        var topLevelValue: Int by Delegate()
        class Holder { var memberValue: Int by Delegate() }
        object Singleton { var objectValue: Int by Delegate() }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let arena = module.arena

        func property(_ path: [String]) throws -> SymbolID {
            try #require(sema.symbols.lookup(fqName: path.map(context.interner.intern)))
        }

        func accessor(_ property: SymbolID, getter: Bool) throws -> KIRFunction {
            let symbol = getter
                ? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                : SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
            let function = arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function.symbol == symbol ? function : nil
            }.first
            return try #require(function)
        }

        func hasGlobalLoad(_ storage: SymbolID, in function: KIRFunction) -> Bool {
            function.body.contains { instruction in
                guard case let .loadGlobal(_, symbol) = instruction else { return false }
                return symbol == storage
            }
        }

        func calls(_ name: String, in function: KIRFunction) -> Bool {
            extractCallees(from: function.body, interner: context.interner).contains(name)
        }

        let topLevelProperty = try property(["topLevelValue"])
        let topLevelStorage = try #require(sema.symbols.delegateStorageSymbol(for: topLevelProperty))
        let topLevelGetter = try accessor(topLevelProperty, getter: true)
        let topLevelSetter = try accessor(topLevelProperty, getter: false)
        #expect(hasGlobalLoad(topLevelStorage, in: topLevelGetter))
        #expect(hasGlobalLoad(topLevelStorage, in: topLevelSetter))

        let objectProperty = try property(["Singleton", "objectValue"])
        let objectStorage = try #require(sema.symbols.delegateStorageSymbol(for: objectProperty))
        let objectGetter = try accessor(objectProperty, getter: true)
        let objectSetter = try accessor(objectProperty, getter: false)
        #expect(hasGlobalLoad(objectStorage, in: objectGetter))
        #expect(hasGlobalLoad(objectStorage, in: objectSetter))

        let owner = try property(["Holder"])
        let memberProperty = try property(["Holder", "memberValue"])
        let memberStorage = try #require(sema.symbols.delegateStorageSymbol(for: memberProperty))
        let fieldOffset = try #require(sema.symbols.nominalLayout(for: owner)?.fieldOffsets[memberStorage])
        for (function, operatorName) in [
            (try accessor(memberProperty, getter: true), "getValue"),
            (try accessor(memberProperty, getter: false), "setValue"),
        ] {
            #expect(calls(operatorName, in: function))
            #expect(!hasGlobalLoad(memberStorage, in: function))
            let fieldLoad = function.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      context.interner.resolve(callee) == "kk_array_get_inbounds"
                else { return nil }
                return arguments
            }.first
            let arguments = try #require(fieldLoad)
            #expect(arguments.count == 2)
            let receiver = try #require(arguments.first)
            let receiverSymbol = function.body.compactMap { instruction -> SymbolID? in
                guard case let .constValue(result, .symbolRef(symbol)) = instruction,
                      result == receiver
                else { return nil }
                return symbol
            }.first
            #expect(receiverSymbol.map { symbol in function.params.contains { $0.symbol == symbol } } == true)
            let offsetExpression = try #require(arguments.last)
            let encodedOffset = function.body.compactMap { instruction -> Int64? in
                guard case let .constValue(result, .intLiteral(value)) = instruction,
                      result == offsetExpression
                else { return nil }
                return value
            }.first
            #expect(encodedOffset == Int64(fieldOffset))
            #expect(!calls("getDelegate", in: function))
        }
    }
}

private func referencePlan(_ input: DelegateHandleStoragePlanInput) -> DelegateHandleStoragePlan {
    if input.ownerKind == DelegateHandleOwnerKind.enumClassOwner.rawValue,
       input.hasImplicitReceiver,
       input.hasEnumStorageName
    {
        return .enumPropertyHelper
    }
    let storesInField = switch input.ownerKind {
    case DelegateHandleOwnerKind.classOwner.rawValue, DelegateHandleOwnerKind.interfaceOwner.rawValue:
        true
    case DelegateHandleOwnerKind.objectOwner.rawValue:
        input.isObjectLiteralProperty
    default:
        false
    }
    if input.hasFieldOffset, storesInField {
        if input.hasDispatchReceiver { return .dispatchReceiverField }
        if input.hasImplicitReceiver { return .implicitReceiverField }
    }
    return .global
}
#endif
