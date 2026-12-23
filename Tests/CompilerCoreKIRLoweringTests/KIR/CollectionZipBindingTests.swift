import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CollectionZipBindingTests {
    @Test(arguments: ["List", "Set", "Array", "Iterable", "Collection"], [false, true])
    func selectedPairZipUsesKotlinAndUnboundCallsKeepTheBridge(_ family: String, arrayRHS: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        func nominalType(_ name: String) -> TypeID {
            let symbol = defineSemanticSymbol(
                in: fixture, kind: .interface,
                fqName: name == "Array" ? ["kotlin", name] : ["kotlin", "collections", name]
            )
            return fixture.types.make(
                .classType(ClassType(classSymbol: symbol, args: [.invariant(fixture.types.stringType)], nullability: .nonNull))
            )
        }
        let concrete = nominalType(family)
        let iterable = nominalType("Iterable")
        let receiver = appendTypedExpr(.intLiteral(0, range), type: concrete, fixture: fixture)
        let otherType = arrayRHS ? (family == "Array" ? concrete : nominalType("Array")) : iterable
        let other = appendTypedExpr(.intLiteral(1, range), type: otherType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: concrete)
        let calleeName = interner.intern("zip")
        let args = [CallArgument(expr: other)]

        func lower(withBinding selected: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let call = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: fixture.types.anyType, fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(call, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: [0: 0])
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                call, receiverExpr: receiver, calleeName: calleeName, args: args, ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            let last = try #require(instructions.last)
            guard case let .call(symbol, name, arguments, returned, canThrow, thrown, _, _) = last else {
                Issue.record("Expected a direct pair-zip call")
                return (nil, calleeName)
            }
            #expect(arguments.count == 2)
            #expect(arguments.first == loweredReceiver)
            #expect(returned == result)
            if selected == nil || fixture.symbols.isSyntheticStubSymbol(selected ?? .invalid) {
                #expect(!canThrow)
                #expect(thrown == nil)
            }
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        #expect(fallbackSymbol == nil)
        #expect(interner.resolve(fallbackName) == "__kk_list_zip")

        let synthetic = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["kotlin", "collections", "syntheticZip"], flags: .synthetic
        )
        let signature = FunctionSignature(
            receiverType: iterable, parameterTypes: [iterable], returnType: fixture.types.anyType
        )
        fixture.symbols.setFunctionSignature(signature, for: synthetic)
        let (syntheticSymbol, syntheticName) = try lower(withBinding: synthetic)
        #expect(syntheticSymbol == nil)
        #expect(syntheticName == fallbackName)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("collections"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(signature, for: source)
        for recovered in [false, true] {
            let (symbol, name) = try lower(withBinding: source, recovered: recovered)
            #expect(symbol == source)
            #expect(name == calleeName)
        }
    }
}
