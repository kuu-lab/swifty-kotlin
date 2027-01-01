@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFallbackArgumentNominalAuthorityTests {
    enum RegistrationOrder: String, CaseIterable, Sendable {
        case absent, factoryOnly, factoryFirst, nominalFirst
    }

    private func defineOwners(
        _ path: [String], kind: SymbolKind, order: RegistrationOrder,
        imported: Bool, fixture: TypeCheckFixture
    ) -> (foreign: SymbolID, nominal: SymbolID?, factory: SymbolID?) {
        let symbols = fixture.symbols
        let interner = fixture.interner
        let types = fixture.types
        let flags: SymbolFlags = imported ? [.importedLibrary] : []
        func define(_ name: [String], kind: SymbolKind) -> SymbolID {
            symbols.define(kind: kind, name: interner.intern(name.last!),
                           fqName: name.map(interner.intern), declSite: nil,
                           visibility: .public, flags: flags)
        }
        let foreign = define(["foreign", path.last!], kind: kind)
        var nominal: SymbolID?
        var factory: SymbolID?
        if order == .nominalFirst { nominal = define(path, kind: kind) }
        if order != .absent {
            let symbol = define(path, kind: .function)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: [types.stringType], returnType: types.stringType
            ), for: symbol)
            factory = symbol
            if order != .nominalFirst {
                #expect(symbols.lookup(fqName: path.map(interner.intern)) == symbol)
            }
        }
        if order == .factoryFirst { nominal = define(path, kind: kind) }
        return (foreign, nominal, factory)
    }

    @Test(arguments: RegistrationOrder.allCases, [false, true])
    func bulkArgumentsRequireCanonicalNominalShape(order: RegistrationOrder, imported: Bool) {
        for shape in ["Collection", "Iterable", "Array", "Sequence"] {
            assertBulkArgumentsRequireCanonicalNominalShape(shape: shape, order: order, imported: imported)
        }
    }

    private func assertBulkArgumentsRequireCanonicalNominalShape(
        shape: String, order: RegistrationOrder, imported: Bool
    ) {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        let types = fixture.types
        let interner = fixture.interner
        let path: [String] = switch shape {
        case "Array": ["kotlin", shape]
        case "Sequence": ["kotlin", "sequences", shape]
        default: ["kotlin", "collections", shape]
        }
        let owners = defineOwners(path, kind: shape == "Array" ? .class : .interface,
                                  order: order, imported: imported, fixture: fixture)
        let range = makeRange()
        let arg = fixture.astArena.appendExpr(.nameRef(interner.intern("argument"), range))
        let callback = fixture.astArena.appendExpr(.callableRef(receiver: nil, member: interner.intern("predicate"), range: range))
        var locals: LocalBindings = [:]
        func typed(_ owner: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: [.out(types.intType)], nullability: .nonNull)))
        }
        func admits(_ member: String, type: TypeID) -> Bool {
            fixture.bindings.bindExprType(arg, type: type)
            return fixture.driver.callChecker.collectionFallbackBulkCallArgumentIsAdmissible(
                memberName: interner.intern(member), args: [CallArgument(expr: arg)],
                receiverElementType: types.intType, isMapReceiver: false, ctx: ctx, locals: &locals
            )
        }
        for member in ["containsAll", "addAll", "removeAll", "retainAll"] {
            let applicableShape = shape == "Collection" || member != "containsAll"
            if let nominal = owners.nominal {
                #expect(admits(member, type: typed(nominal)) == applicableShape)
                #expect(!admits(member, type: types.makeNullable(typed(nominal))))
            }
            #expect(!admits(member, type: typed(owners.foreign)))
            #expect(!admits(member, type: types.stringType))
            #expect(admits(member, type: types.nothingType) == (owners.nominal != nil && applicableShape))
            #expect(admits(member, type: types.anyType))
            #expect(admits(member, type: types.errorType))
            #expect(fixture.driver.callChecker.collectionFallbackBulkCallArgumentIsAdmissible(
                memberName: interner.intern(member), args: [CallArgument(expr: callback)],
                receiverElementType: types.intType, isMapReceiver: false, ctx: ctx, locals: &locals
            ) == (member != "containsAll"))
        }
        if let factory = owners.factory {
            #expect(fixture.symbols.functionSignature(for: factory)?.returnType == types.stringType)
        }
    }

    @Test(arguments: RegistrationOrder.allCases, [false, true])
    func shuffledRandomRequiresCanonicalNominalShape(order: RegistrationOrder, imported: Bool) {
        let fixture = makeTypeCheckFixture()
        let ctx = fixture.makeInferenceContext()
        let types = fixture.types
        let interner = fixture.interner
        let owners = defineOwners(["kotlin", "random", "Random"], kind: .class,
                                  order: order, imported: imported, fixture: fixture)
        let range = makeRange()
        let arg = fixture.astArena.appendExpr(.nameRef(interner.intern("randomValue"), range))
        let callback = fixture.astArena.appendExpr(.callableRef(receiver: nil, member: interner.intern("callback"), range: range))
        var locals: LocalBindings = [:]
        func typed(_ owner: SymbolID) -> TypeID {
            types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        }
        func admits(_ type: TypeID, label: InternedString? = nil) -> Bool {
            fixture.bindings.bindExprType(arg, type: type)
            return fixture.driver.callChecker.collectionFallbackShuffledArgumentIsAdmissible(
                callID: arg, args: [CallArgument(label: label, expr: arg)], ctx: ctx, locals: &locals
            )
        }
        if let nominal = owners.nominal {
            #expect(admits(typed(nominal)))
            #expect(admits(typed(nominal), label: interner.intern("random")))
            #expect(!admits(typed(nominal), label: interner.intern("wrong")))
            #expect(!admits(types.makeNullable(typed(nominal))))
        }
        #expect(!admits(typed(owners.foreign)))
        #expect(!admits(types.stringType))
        #expect(admits(types.nothingType))
        #expect(admits(types.anyType))
        #expect(admits(types.errorType))
        #expect(!fixture.driver.callChecker.collectionFallbackShuffledArgumentIsAdmissible(
            callID: callback, args: [CallArgument(expr: callback)], ctx: ctx, locals: &locals
        ))
        if let factory = owners.factory {
            #expect(fixture.symbols.functionSignature(for: factory)?.returnType == types.stringType)
        }
    }
}
