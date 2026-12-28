@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct SpecialBuiltinBarrierDefaultLeanTests {
    @Test(arguments: [0, 1, 2])
    func selectsDefaultByOwnerNameAndArity(arity: Int) {
        let entries: [(owner: String, name: String, result: KIRSpecialBuiltinBarrierDefault)] = [
            ("Collection", "contains", .booleanFalse),
            ("Collection", "containsAll", .booleanFalse),
            ("Set", "contains", .booleanFalse),
            ("MutableCollection", "remove", .booleanFalse),
            ("MutableCollection", "removeAll", .booleanFalse),
            ("MutableCollection", "retainAll", .booleanFalse),
            ("MutableSet", "remove", .booleanFalse),
            ("MutableSet", "removeAll", .booleanFalse),
            ("MutableSet", "retainAll", .booleanFalse),
            ("MutableList", "remove", .booleanFalse),
            ("MutableList", "removeAll", .booleanFalse),
            ("MutableList", "retainAll", .booleanFalse),
            ("Map", "containsKey", .booleanFalse),
            ("Map", "containsValue", .booleanFalse),
            ("List", "indexOf", .indexNegativeOne),
            ("List", "lastIndexOf", .indexNegativeOne),
            ("Map", "get", .nullValue),
            ("MutableMap", "remove", .nullValue),
        ]
        let owners = Set(entries.map(\.owner) + ["OtherCollection"])
        let names = Set(entries.map(\.name) + ["removeAt", "containsKey\0suffix"])
        let (sema, _, _, interner) = makeSemaModule()

        for owner in owners.sorted() {
            for name in names.sorted() {
                let expected = arity == 1 ? entries.first { $0.owner == owner && $0.name == name }?.result : nil
                let method = defineSymbol(["kotlin", "collections", owner, name], arity: arity, sema: sema, interner: interner)
                let result = kirSpecialBuiltinBarrierDefault(for: method, sema: sema, interner: interner)
                #expect(result == expected, "\(owner).\(name)/\(arity)")
            }
        }
    }

    @Test
    func requiresKotlinCollectionFunctionWithSignature() {
        let (sema, _, _, interner) = makeSemaModule()
        let wrongPackage = defineSymbol(["example", "collections", "Map", "get"], sema: sema, interner: interner)
        let wrongNamespace = defineSymbol(["kotlin", "example", "Map", "get"], sema: sema, interner: interner)
        let nestedOwner = defineSymbol(["kotlin", "collections", "Container", "Map", "get"], sema: sema, interner: interner)
        let property = defineSymbol(["kotlin", "collections", "Map", "get"], kind: .property, sema: sema, interner: interner)
        let noSignature = defineSymbol(["kotlin", "collections", "Map", "containsKey"], arity: nil, sema: sema, interner: interner)

        for symbol in [wrongPackage, wrongNamespace, nestedOwner, property, noSignature, .invalid] {
            #expect(kirSpecialBuiltinBarrierDefault(for: symbol, sema: sema, interner: interner) == nil)
        }
    }

    @Test
    func preservesCanonicalStringEqualityAcrossBridge() {
        let (sema, _, _, interner) = makeSemaModule()
        let method = defineSymbol(["kotlin", "collections", "Map", "contains\u{212A}ey"], sema: sema, interner: interner)

        #expect(kirSpecialBuiltinBarrierDefault(for: method, sema: sema, interner: interner) == .booleanFalse)
    }

    @Test
    func bridgeBarrierReturnsKeepLiteralTypeAndEnumReceiverUnboxing() throws {
        let cases: [(owner: String, member: String, expected: KIRExprKind)] = [
            ("Collection", "contains", .boolLiteral(false)),
            ("List", "indexOf", .intLiteral(-1)),
            ("Map", "get", .null),
        ]
        for entry in cases {
            let fixture = makeKIRDirectLoweringFixture()
            let sema = fixture.sema
            let types = fixture.types
            let interner = fixture.interner
            let interface = defineSemanticSymbol(
                in: fixture, kind: .interface, fqName: ["kotlin", "collections", entry.owner]
            )
            let nominal = defineSemanticSymbol(in: fixture, kind: .enumClass, fqName: ["probe", "Entry"])
            let interfaceMethod = defineSemanticSymbol(
                in: fixture, kind: .function, fqName: ["kotlin", "collections", entry.owner, entry.member]
            )
            let implementation = defineSemanticSymbol(
                in: fixture, kind: .function, fqName: ["probe", "Entry", entry.member]
            )
            fixture.symbols.setParentSymbol(interface, for: interfaceMethod)
            fixture.symbols.setParentSymbol(nominal, for: implementation)
            let interfaceType = types.make(.classType(ClassType(classSymbol: interface, args: [], nullability: .nonNull)))
            let nominalType = types.make(.classType(ClassType(classSymbol: nominal, args: [], nullability: .nonNull)))
            let returnType: TypeID = switch entry.expected {
            case .boolLiteral: types.booleanType
            case .intLiteral: types.intType
            default: types.nullableAnyType
            }
            let interfaceSig = FunctionSignature(
                receiverType: interfaceType, parameterTypes: [types.nullableAnyType], returnType: returnType
            )
            let implementationSig = FunctionSignature(
                receiverType: nominalType, parameterTypes: [types.intType],
                returnType: returnType == types.nullableAnyType ? types.intType : types.nullableAnyType
            )
            fixture.symbols.setFunctionSignature(interfaceSig, for: interfaceMethod)
            fixture.symbols.setFunctionSignature(implementationSig, for: implementation)
            let bridge = itableBridgeSymbolForMethod(
                interfaceMethod: interfaceMethod, implementation: implementation, nominalSymbol: nominal,
                implementationSignature: implementationSig,
                arena: fixture.kirArena, sema: sema, interner: interner
            )
            #expect(bridge != implementation)
            let fn = try #require(fixture.kirArena.function(for: bridge))
            try #require(fn.body.count >= 4)
            guard case let .constValue(defaultValue, literal) = fn.body[fn.body.count - 3],
                  case let .returnValue(returnedValue) = fn.body[fn.body.count - 2]
            else {
                Issue.record("Missing typed barrier default return")
                continue
            }
            #expect(literal == entry.expected)
            #expect(defaultValue == returnedValue)
            #expect(fixture.kirArena.exprType(defaultValue) == returnType)

            let receiverParam = try #require(fn.params.first)
            let receiverExpr = try #require(fn.body.compactMap { instruction -> KIRExprID? in
                guard case let .constValue(result, .symbolRef(symbol)) = instruction,
                      symbol == receiverParam.symbol else { return nil }
                return result
            }.first)
            let receiverUnbox = try #require(kirCalls(in: fn.body).first { call in
                call.arguments == [receiverExpr]
                    && call.result.flatMap { fixture.kirArena.exprType($0) } == nominalType
            })
            #expect(!receiverUnbox.canThrow)
            let forwarded = try #require(kirCalls(in: fn.body).first { $0.symbol == implementation })
            #expect(forwarded.arguments.first == receiverUnbox.result)
        }
    }

    private func defineSymbol(
        _ path: [String],
        kind: SymbolKind = .function,
        arity: Int? = 1,
        sema: SemaModule,
        interner: StringInterner
    ) -> SymbolID {
        let fqName = path.map(interner.intern)
        let symbol = sema.symbols.define(
            kind: kind, name: fqName.last!, fqName: fqName, declSite: nil, visibility: .public
        )
        if let arity {
            sema.symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: Array(repeating: sema.types.nullableAnyType, count: arity),
                returnType: sema.types.nullableAnyType
            ), for: symbol)
        }
        return symbol
    }
}
