import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringRegexExtensionBindingTests {
    @Test(arguments: ["option", "options", "contains"])
    func selectedKotlinExtensionUsesOrdinaryCallAndRetainsUnboundBridge(_ overload: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        func nominalType(_ package: String, _ name: String) -> TypeID {
            let symbol = defineSemanticSymbol(
                in: fixture, kind: .class, fqName: ["kotlin", package, name]
            )
            return fixture.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let regexType = nominalType("text", "Regex")
        let argumentType = switch overload {
        case "option": nominalType("text", "RegexOption")
        case "options": nominalType("collections", "Set")
        default: regexType
        }
        let resultType = overload == "contains" ? fixture.types.booleanType : regexType
        let calleeName = interner.intern(overload == "contains" ? "contains" : "toRegex")
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.stringType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        let operand = appendTypedExpr(.intLiteral(1, range), type: argumentType, fixture: fixture)
        let args = [CallArgument(expr: operand)]

        func lower(with symbol: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let expr = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: resultType, fixture: fixture
            )
            if let symbol {
                if recovered {
                    fixture.bindings.bindCallableTarget(expr, target: .symbol(symbol))
                } else {
                    fixture.bindings.bindCall(
                        expr,
                        binding: CallBinding(chosenCallee: symbol, substitutedTypeArguments: [], parameterMapping: [0: 0])
                    )
                }
            }
            var instructions: [KIRInstruction] = []
            let result = fixture.driver.callLowerer.lowerMemberLikeCallExpr(
                expr, receiverExpr: receiver, calleeName: calleeName, args: args, ast: fixture.ast,
                sema: fixture.sema, arena: fixture.kirArena, interner: interner,
                propertyConstantInitializers: [:], requireNonNullableReceiverForConstFold: false,
                prependReceiverForUnresolvedCollectionCall: true, instructions: &instructions,
                loweredReceiverOverride: loweredReceiver
            )
            let last = try #require(instructions.last)
            guard case let .call(symbol, name, args, returned, canThrow, thrown, _, _) = last else {
                Issue.record("Expected extension or fallback to produce a direct call")
                return (nil, calleeName)
            }
            #expect(args.count == 2)
            #expect(args.first == loweredReceiver)
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        let expectedBridge = switch overload {
        case "option": "__kk_string_toRegex_with_option_flat"
        case "options": "__kk_string_toRegex_with_options_flat"
        default: "__kk_string_contains_regex_flat"
        }
        #expect(fallbackSymbol == nil)
        #expect(interner.resolve(fallbackName) == expectedBridge)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("text"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: fixture.types.stringType, parameterTypes: [argumentType], returnType: resultType),
            for: source
        )
        for recovered in [false, true] {
            let (boundSymbol, boundName) = try lower(with: source, recovered: recovered)
            #expect(boundSymbol == source)
            #expect(boundName == calleeName)
        }
    }
}
