import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringToRegexBindingTests {
    @Test(arguments: ["toRegex", "matches"])
    func regexCallRespectsKotlinBindingWithoutInventingUnboundBridge(_ name: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let regexSymbol = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "text", "Regex"])
        let regexType = fixture.types.make(
            .classType(ClassType(classSymbol: regexSymbol, args: [], nullability: .nonNull))
        )
        let receiver = appendTypedExpr(.intLiteral(0, range), type: fixture.types.stringType, fixture: fixture)
        let loweredReceiver = fixture.kirArena.appendTemporary(type: fixture.types.stringType)
        let calleeName = interner.intern(name)
        let resultType = name == "matches" ? fixture.types.booleanType : regexType
        let operand = appendTypedExpr(.intLiteral(1, range), type: regexType, fixture: fixture)
        let args = name == "matches" ? [CallArgument(expr: operand)] : []

        func lower(withBinding selected: SymbolID? = nil, recovered: Bool = false) throws -> (SymbolID?, InternedString) {
            let call = appendTypedExpr(
                .memberCall(receiver: receiver, callee: calleeName, typeArgs: [], args: args, range: range),
                type: resultType,
                fixture: fixture
            )
            if let selected {
                if recovered {
                    fixture.bindings.bindCallableTarget(call, target: .symbol(selected))
                } else {
                    fixture.bindings.bindCall(
                        call, binding: CallBinding(chosenCallee: selected, substitutedTypeArguments: [], parameterMapping: args.isEmpty ? [:] : [0: 0])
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
            let instruction = try #require(instructions.last)
            guard case let .call(symbol, name, arguments, returned, canThrow, thrown, _, _) = instruction else {
                Issue.record("Expected a call")
                return (nil, calleeName)
            }
            if symbol != nil {
                #expect(arguments.count == 1 + args.count)
                #expect(arguments.first == loweredReceiver)
            }
            #expect(!canThrow)
            #expect(thrown == nil)
            #expect(returned == result)
            return (symbol, name)
        }

        let (fallbackSymbol, fallbackName) = try lower()
        #expect(fallbackSymbol == nil)
        #expect(fallbackName == calleeName)

        let source = fixture.symbols.define(
            kind: .function, name: calleeName,
            fqName: [interner.intern("kotlin"), interner.intern("text"), calleeName],
            declSite: range, visibility: .public
        )
        fixture.symbols.setFunctionSignature(
            FunctionSignature(receiverType: fixture.types.stringType, parameterTypes: args.isEmpty ? [] : [regexType], returnType: resultType),
            for: source
        )
        for recovered in [false, true] {
            let (symbol, name) = try lower(withBinding: source, recovered: recovered)
            #expect(symbol == source)
            #expect(name == calleeName)
        }
    }

    @Test
    func missingRegexDeclarationsRemainSemaErrorsWithoutStdlib() throws {
        _ = try semaContext(from: """
        class Regex
        fun missing(s: String) = s.toRegex()
        fun missingMatches(s: String, regex: Regex) = s.matches(regex)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func userExtensionsUseTheirOwnDeclarationsWithoutStdlib() throws {
        let context = try kirContext(from: """
        fun String.toRegex(): Int = 1
        fun String.matches(value: Int): Boolean = value == 1
        fun local(s: String): Boolean = s.matches(s.toRegex())
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let local = try findKIRFunction(named: "local", in: try #require(context.kir), interner: context.interner)
        for (name, arity) in [("toRegex", 1), ("matches", 2)] {
            let target = try #require(sema.symbols.lookupAll(fqName: [context.interner.intern(name)]).first {
                sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.stringType
            })
            #expect(local.body.contains { instruction in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction else { return false }
                return symbol == target && arguments.count == arity
            })
        }
    }
}
