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
