@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableListDeclarationIdentityTests {
    @Test(arguments: [false, true], [false, true])
    func mutableListFactoryDoesNotOwnNominalOrBinder(imported: Bool, hasNominal: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let name = interner.intern("MutableList")
        let path = pkg + [name]
        let binderName = interner.intern("E")
        let binderPath = path + [binderName]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.importedLibrary] : []
        let factory = symbols.define(
            kind: .function, name: name, fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        )
        let factoryBinder = symbols.define(
            kind: .typeParameter, name: binderName, fqName: binderPath,
            declSite: imported ? nil : range, visibility: .private, flags: flags
        )
        symbols.setParentSymbol(factory, for: factoryBinder)
        let factoryType = types.make(.typeParam(TypeParamType(symbol: factoryBinder, nullability: .nonNull)))
        let factorySignature = FunctionSignature(
            parameterTypes: [factoryType], returnType: factoryType, typeParameterSymbols: [factoryBinder]
        )
        symbols.setFunctionSignature(factorySignature, for: factory)
        let list = phase.ensureInterfaceSymbol(named: "List", in: pkg, symbols: symbols, interner: interner)
        let mutableCollection = phase.ensureInterfaceSymbol(named: "MutableCollection", in: pkg, symbols: symbols, interner: interner)
        let mutableIterable = phase.ensureInterfaceSymbol(named: "MutableIterable", in: pkg, symbols: symbols, interner: interner)
        let declaredNominal: SymbolID?
        let declaredBinder: SymbolID?
        if hasNominal {
            let owner = symbols.define(
                kind: .interface, name: name, fqName: path,
                declSite: imported ? nil : range, visibility: .public, flags: flags
            )
            let parameter = symbols.define(
                kind: .typeParameter, name: binderName,
                fqName: path + [interner.intern("$iface\(owner.rawValue)"), binderName],
                declSite: imported ? nil : range, visibility: .private, flags: flags
            )
            types.setNominalTypeParameterSymbols([parameter], for: owner)
            types.setNominalTypeParameterVariances([.invariant], for: owner)
            declaredNominal = owner
            declaredBinder = parameter
        } else {
            declaredNominal = nil
            declaredBinder = nil
            // The imported supertype patch also must not treat a factory as a nominal.
            phase.patchImportedMutableListSupertypes(symbols: symbols, types: types, interner: interner)
        }
        var previousBinder: SymbolID?
        for _ in 0 ..< 2 {
            let nominal = phase.registerSyntheticMutableListStub(
                symbols: symbols, types: types, interner: interner, kotlinCollectionsPkg: pkg,
                listInterfaceSymbol: list, mutableCollectionInterfaceSymbol: mutableCollection,
                mutableIterableInterfaceSymbol: mutableIterable
            )
            let binder = try #require(types.nominalTypeParameterSymbols(for: nominal).first)
            #expect(nominal != factory && binder != factoryBinder)
            #expect(symbols.symbol(nominal)?.kind == .interface)
            #expect(symbols.lookupNominal(fqName: path) == nominal)
            #expect(symbols.lookupAll(fqName: path).count == 2)
            #expect(symbols.lookupAll(fqName: binderPath) == [factoryBinder])
            #expect(types.nominalOwner(ofTypeParameter: binder) == nominal)
            #expect(types.nominalTypeParameterSymbols(for: factory).isEmpty)
            #expect(symbols.directSupertypes(for: factory).isEmpty)
            #expect(symbols.parentSymbol(for: factoryBinder) == factory)
            #expect(symbols.functionSignature(for: factory) == factorySignature)
            #expect(types.nominalTypeParameterVariances(for: nominal) == [.invariant])
            if let declaredNominal, let declaredBinder {
                #expect(nominal == declaredNominal && binder == declaredBinder)
                #expect(symbols.directSupertypes(for: nominal).isEmpty)
            } else {
                let binderType = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
                #expect(symbols.directSupertypes(for: nominal) == [list, mutableCollection, mutableIterable])
                #expect(types.nominalSupertypeTypeArgs(for: nominal, supertype: list) == [.out(binderType)])
                #expect(types.nominalSupertypeTypeArgs(for: nominal, supertype: mutableCollection) == [.invariant(binderType)])
                #expect(types.nominalSupertypeTypeArgs(for: nominal, supertype: mutableIterable) == [.invariant(binderType)])
            }
            if let previousBinder {
                #expect(binder == previousBinder)
            }
            previousBinder = binder
        }
    }

    @Test func userExtensionsRetainTheirPredicateTypeDespiteReceiverSpelling() throws {
        let ctx = try semaContext(from: """
        package shadows
        class MutableList<T>
        fun <T> MutableList<T>.removeAll(predicate: (String) -> Boolean): String =
            if (predicate("value")) "own" else "bad"
        fun <T> MutableList<T>.retainAll(predicate: (String) -> Boolean): String =
            if (predicate("value")) "own" else "bad"
        fun a(x: MutableList<Int>): String = x.removeAll { it.length > 0 }
        fun b(x: MutableList<Int>): String = x.retainAll { it.length > 0 }
        fun canonicalRemove(x: kotlin.collections.MutableList<Int>): Boolean =
            x.removeAll { it > 1 }
        fun canonicalRetain(x: kotlin.collections.ArrayList<Int>): Boolean =
            x.retainAll { it > 1 }
        fun safeRemove(x: kotlin.collections.MutableList<Int>?): Boolean? =
            x?.removeAll { it > 1 }
        fun safeRetain(x: kotlin.collections.ArrayList<Int>?): Boolean? =
            x?.retainAll { it > 1 }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var owners: Set<String> = []
        var matchingCalls = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["removeAll", "retainAll"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            owners.insert(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            matchingCalls += 1
        }
        #expect(matchingCalls == 6)
        #expect(owners == ["shadows.removeAll", "shadows.retainAll",
                           "kotlin.collections.removeAll", "kotlin.collections.retainAll"])
    }

    @Test func mutableListClassifierUsesDeclarationIdentity() throws {
        let fixture = makeTypeCheckFixture()
        let classifier = ReceiverClassifier(sema: fixture.sema, interner: fixture.interner)
        for (path, expected) in [
            (["kotlin", "collections", "MutableList"], true),
            (["kotlin", "collections", "ArrayList"], true),
            (["shadows", "MutableList"], false),
            (["MutableList"], false),
            (["kotlin", "collections", "nested", "MutableList"], false),
        ] {
            let names = path.map { fixture.interner.intern($0) }
            let symbol = fixture.symbols.define(
                kind: .class, name: try #require(names.last), fqName: names,
                declSite: nil, visibility: .public
            )
            let type = fixture.types.make(.classType(ClassType(
                classSymbol: symbol, args: [.invariant(fixture.types.intType)],
                nullability: .nonNull
            )))
            #expect(classifier.isMutableListCollectionType(type) == expected)
        }
    }
}
