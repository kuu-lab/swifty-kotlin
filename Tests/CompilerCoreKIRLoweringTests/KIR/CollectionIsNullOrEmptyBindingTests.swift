import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CollectionIsNullOrEmptyBindingTests {
    @Test(arguments: ["Collection", "List", "Set", "Map", "Array"])
    func selectedCollectionExtensionUsesOrdinaryCallAndUnboundProbeKeepsBridge(_ family: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        func nullableCollection(_ name: String) -> TypeID {
            let typeSymbol = defineSemanticSymbol(
                in: fixture, kind: name == "Array" ? .class : .interface,
                fqName: name == "Array" ? ["kotlin", name] : ["kotlin", "collections", name]
            )
            let genericArgs: [TypeArg] = name == "Map"
                ? [.invariant(fixture.types.stringType), .invariant(fixture.types.intType)]
                : [.invariant(fixture.types.intType)]
            return fixture.types.make(
                .classType(ClassType(classSymbol: typeSymbol, args: genericArgs, nullability: .nullable))
            )
        }
        let receiverType = nullableCollection(family)
        let declarationReceiver = ["Map", "Collection", "Array"].contains(family)
            ? receiverType : nullableCollection("Collection")
        let calleeName = interner.intern("isNullOrEmpty")
        let receiver = appendTypedExpr(.intLiteral(0, range), type: receiverType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: receiverType)

        func lower(withBinding source: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: [], range: range),
                type: fixture.types.booleanType, fixture: fixture
            )
            if let source {
                if recovered {
                    fixture.bindings.bindCallableTarget(expr, target: .symbol(source))
                } else {
                    fixture.bindings.bindCall(
                        expr, binding: CallBinding(chosenCallee: source, substitutedTypeArguments: [], parameterMapping: [:])
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: calleeName, args: [], ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            try #require(instructions.count == 1)
            guard case let .call(symbol, name, args, returned, canThrow, thrown, _, _) = instructions[0] else {
                Issue.record("Expected a sole direct call")
                return (nil, calleeName)
            }
            #expect(args == [loweredReceiver])
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        let expectedBridge = switch family {
        case "List": "kk_list_is_empty"
        case "Set": "__kk_set_is_empty"
        case "Map": "__kk_map_is_empty"
        case "Array": "kk_array_is_empty"
        default: "__kk_collection_isEmpty"
        }
        #expect(fallbackSymbol == nil)
        #expect(interner.resolve(fallbackName) == expectedBridge)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: family == "Array"
                ? [interner.intern("kotlin"), calleeName]
                : [interner.intern("kotlin"), interner.intern("collections"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: declarationReceiver, parameterTypes: [], returnType: fixture.types.booleanType),
            for: source
        )
        for recovered in [false, true] {
            let (boundSymbol, boundName) = try lower(withBinding: source, recovered: recovered)
            #expect(boundSymbol == source)
            #expect(boundName == calleeName)
        }
    }
}
