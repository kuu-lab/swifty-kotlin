import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringToRegexBindingTests {
    @Test
    func receiverOnlyCallRespectsKotlinBindingAndRetainsUnboundBridge() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let regexSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "text", "Regex"])
        let regexType = fixture.types.make(
            .classType(ClassType(classSymbol: regexSymbol, args: [], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.stringType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        let calleeName = interner.intern("toRegex")

        func lower(withBinding selected: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let call = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: [], range: range),
                type: regexType,
                fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(call, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: [:])
                    )
                }
            }

            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                call, receiverExpr: receiver, calleeName: calleeName, args: [], ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            try #require(instructions.count == 1)
            guard case let .call(symbol, name, arguments, returned, _, _, _, _) = instructions[0] else {
                Issue.record("Expected a single receiver-only call")
                return (nil, calleeName)
            }
            #expect(arguments == [loweredReceiver])
            #expect(returned == result)
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        #expect(fallbackSymbol == nil)
        #expect(interner.resolve(fallbackName) == "__kk_string_toRegex_flat")

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("text"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: fixture.types.stringType, parameterTypes: [], returnType: regexType),
            for: source
        )
        for recovered in [false, true] {
            let (symbol, name) = try lower(withBinding: source, recovered: recovered)
            #expect(symbol == source)
            #expect(name == calleeName)
        }
    }
}
