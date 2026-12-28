import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct StringRegexExtensionBindingTests {
    @Test(arguments: ["option", "options", "contains"])
    func selectedKotlinExtensionUsesOrdinaryCallWithoutFabricatingUnboundBridge(_ overload: String) throws {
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
                Issue.record("Expected extension or unresolved name to produce a direct call")
                return (nil, calleeName)
            }
            if symbol != nil {
                #expect(args.count == 2)
                #expect(args.first == loweredReceiver)
            }
            #expect(returned == result)
            #expect(!canThrow)
            #expect(thrown == nil)
            return (symbol, name)
        }

        // This deliberately malformed direct KIR fixture has no Sema binding.
        // Do not invent an executable runtime ABI for an unresolved call.
        let (unboundSymbol, unboundName) = try lower()
        #expect(unboundSymbol == nil)
        #expect(unboundName == calleeName)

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

    @Test
    func missingRegexDeclarationsRemainSemaErrorsWithoutStdlib() throws {
        _ = try semaContext(from: """
        class RegexOption
        class Regex
        fun missingOption(s: String, option: RegexOption) = s.toRegex(option)
        fun missingContains(s: String, regex: Regex) = s.contains(regex)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func localStringExtensionLowersOrdinarilyWithoutStdlib() throws {
        let ctx = try kirContext(from: """
        fun String.toRegex(value: Int): Int = value + 1
        fun local(s: String): Int = s.toRegex(8)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let target = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("toRegex")]).first {
            sema.symbols.functionSignature(for: $0)?.receiverType == sema.types.stringType
        })
        let kir = try #require(ctx.kir)
        let caller = try #require(kir.arena.declarations.compactMap { decl -> KIRFunction? in
            guard case let .function(function) = decl else { return nil }
            return function
        }.first { ctx.interner.resolve($0.name) == "local" })
        #expect(caller.body.contains { instruction in
            guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
            return symbol == target && args.count == 2
        })
    }

    @Test
    func sourceBackedMemberSelectionDistinguishesFunctionOwnershipAndKind() {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let range = makeRange()
        let lowerer = fixture.driver.callLowerer
        let name = interner.intern("selectionProbe")
        let source = fixture.symbols.define(
            kind: .function, name: name, fqName: [name],
            declSite: range, visibility: .public
        )
        let sourceSynthetic = fixture.symbols.define(
            kind: .function, name: name, fqName: [interner.intern("sourceSynthetic"), name],
            declSite: range, visibility: .public, flags: [.synthetic]
        )
        let imported = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["imported", "selectionProbe"], flags: [.importedLibrary, .synthetic]
        )
        let stub = defineSemanticSymbol(
            in: fixture, kind: .function, fqName: ["stub", "selectionProbe"], flags: .synthetic
        )
        let property = fixture.symbols.define(
            kind: .property, name: name, fqName: [interner.intern("property"), name],
            declSite: range, visibility: .public
        )
        for id in [source, sourceSynthetic, imported] {
            let selection = lowerer.sourceBackedMemberFunctionSelection(id, sema: fixture.sema)
            #expect(selection?.0 == id)
            #expect(selection?.1.id == id)
        }
        for id in [nil, SymbolID.invalid, SymbolID(rawValue: Int32.max), stub, property] {
            #expect(lowerer.sourceBackedMemberFunctionSelection(id, sema: fixture.sema) == nil)
        }
    }
}
