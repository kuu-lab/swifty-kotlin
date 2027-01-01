@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct IteratorFactoryNominalAuthorityTests {
    enum Order: CaseIterable, Sendable {
        case factoryOnly
        case factoryThenInterface
        case interfaceThenFactory
    }

    @Test(arguments: Order.allCases, [false, true])
    func iteratorFactoryNeverOwnsIteratorMembers(order: Order, imported: Bool) throws {
        let phase = DataFlowSemaPhase()
        let fixture = makeTypeCheckFixture()
        let symbols = fixture.symbols
        let types = fixture.types
        let interner = fixture.interner
        let pkg = ["kotlin", "collections"].map(interner.intern)
        let names = ["Iterator", "MutableIterator"]
        let site = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 1), offset: 0),
            end: SourceLocation(file: FileID(rawValue: 1), offset: 1)
        )
        let origin: SymbolFlags = imported ? [.importedLibrary] : []
        var factories: [String: SymbolID] = [:]
        var signatures: [String: FunctionSignature] = [:]
        var interfaces: [String: SymbolID] = [:]
        var interfaceParameters: [String: SymbolID] = [:]
        for name in names {
            let id = interner.intern(name)
            let fqName = pkg + [id]
            let paramName = interner.intern("T")
            func defineFactory() {
                let symbol = symbols.define(kind: .function, name: id, fqName: fqName,
                    declSite: imported ? nil : site, visibility: .public, flags: origin)
                let parameter = symbols.define(kind: .typeParameter, name: paramName, fqName: fqName + [paramName],
                    declSite: imported ? nil : site, visibility: .private, flags: origin)
                symbols.setParentSymbol(symbol, for: parameter)
                let type = types.make(.typeParam(TypeParamType(symbol: parameter)))
                let signature = FunctionSignature(parameterTypes: [type], returnType: type, typeParameterSymbols: [parameter])
                symbols.setFunctionSignature(signature, for: symbol)
                factories[name] = symbol
                signatures[name] = signature
            }
            func defineInterface() {
                let symbol = symbols.define(kind: .interface, name: id, fqName: fqName,
                    declSite: imported ? nil : site, visibility: .public, flags: origin)
                let parameter = symbols.define(kind: .typeParameter, name: paramName,
                    fqName: fqName + [interner.intern("$iface\(symbol.rawValue)"), paramName],
                    declSite: imported ? nil : site, visibility: .private, flags: origin)
                types.setNominalTypeParameterSymbols([parameter], for: symbol)
                interfaces[name] = symbol
                interfaceParameters[name] = parameter
            }
            if order == .interfaceThenFactory { defineInterface() }
            defineFactory()
            if order == .factoryThenInterface { defineInterface() }
        }
        for _ in 0 ..< 2 {
            phase.registerSyntheticCollectionStubs(symbols: symbols, types: types, interner: interner)
            var selected: [String: SymbolID] = [:]
            for name in names {
                let fqName = pkg + [interner.intern(name)]
                let factory = try #require(factories[name])
                let signature = try #require(signatures[name])
                let rows = symbols.lookupAll(fqName: fqName)
                #expect(rows.contains(factory))
                let interfaceRows = rows.filter { symbols.symbol($0)?.kind == .interface }
                try #require(interfaceRows.count == 1)
                let nominal = interfaceRows[0]
                selected[name] = nominal
                if let existing = interfaces[name] { #expect(nominal == existing) }
                let params = types.nominalTypeParameterSymbols(for: nominal)
                try #require(params.count == 1)
                #expect(params != signature.typeParameterSymbols)
                if let existing = interfaceParameters[name] { #expect(params[0] == existing) }
                #expect(symbols.functionSignature(for: factory) == signature)
                #expect(symbols.propertyType(for: factory) == nil)
                #expect(symbols.directSupertypes(for: factory).isEmpty)
                #expect(types.nominalTypeParameterSymbols(for: factory).isEmpty)
                #expect(symbols.children(of: factory) == signature.typeParameterSymbols)
                for member in name == "Iterator" ? ["hasNext", "next"] : ["remove"] {
                    let members = symbols.lookupAll(fqName: fqName + [interner.intern(member)])
                    #expect(members.contains { symbols.parentSymbol(for: $0) == nominal })
                    #expect(!members.contains { symbols.parentSymbol(for: $0) == factory })
                }
            }
            let iterator = try #require(selected["Iterator"])
            let mutableIterator = try #require(selected["MutableIterator"])
            #expect(symbols.directSupertypes(for: mutableIterator).contains(iterator))
            #expect(types.directNominalSupertypes(for: mutableIterator).contains(iterator))
            for (path, expected) in [
                (["kotlin", "collections", "Iterable", "iterator"], iterator),
                (["kotlin", "collections", "Collection", "iterator"], iterator),
                (["kotlin", "collections", "List", "iterator"], iterator),
                (["kotlin", "collections", "MutableIterable", "iterator"], mutableIterator),
                (["kotlin", "sequences", "Sequence", "iterator"], iterator),
            ] {
                let member = try #require(symbols.lookup(fqName: path.map(interner.intern)))
                let signature = try #require(symbols.functionSignature(for: member))
                guard case let .classType(returned) = types.kind(of: signature.returnType) else {
                    Issue.record("Expected iterator return type for \(path)")
                    continue
                }
                #expect(returned.classSymbol == expected)
            }
            let repr = phase.syntheticIteratorType(elementType: types.intType, symbols: symbols, types: types, interner: interner)
            guard case let .classType(returned) = types.kind(of: repr) else {
                Issue.record("Expected synthetic iterator type")
                continue
            }
            #expect(returned.classSymbol == iterator)
            let ctx = fixture.makeInferenceContext()
            for (mutable, expected) in [(false, iterator), (true, mutableIterator)] {
                let result = fixture.driver.callChecker.collectionFallbackResultType(
                    memberName: interner.intern("iterator"), receiverElementType: types.intType,
                    isMapReceiver: false, isListReceiver: true, isSetReceiver: false,
                    isMutableReceiver: mutable, args: [], ctx: ctx, sema: fixture.sema, interner: interner
                )
                #expect(result == types.make(.classType(ClassType(
                    classSymbol: expected, args: [.out(types.intType)], nullability: .nonNull
                ))))
            }
        }
        // Direct iterator for-loops must recognize the interface, not the
        // first FQName row (the factory in factory-first imports).
        let iterator = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern("Iterator")]))
        let iteratorType = types.make(.classType(ClassType(
            classSymbol: iterator, args: [.out(types.intType)], nullability: .nonNull
        )))
        let localName = interner.intern("values")
        let local = symbols.define(kind: .local, name: localName, fqName: [localName],
            declSite: site, visibility: .private)
        symbols.setPropertyType(iteratorType, for: local)
        let loopName = interner.intern("value")
        let iterable = fixture.astArena.appendExpr(.nameRef(localName, site))
        let body = fixture.astArena.appendExpr(.nameRef(loopName, site))
        let loop = fixture.astArena.appendExpr(.forExpr(loopVariable: loopName, iterable: iterable, body: body, range: site))
        var locals: LocalBindings = [localName: (iteratorType, local, false, true)]
        _ = fixture.driver.inferExpr(loop, ctx: fixture.makeInferenceContext(), locals: &locals)
        #expect(!fixture.diagnostics.hasError)
        #expect(fixture.bindings.exprType(for: body) == types.intType)
    }

    @Test
    func genericIteratorFactoriesPreserveOrdinarySourceCalls() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            fun <T> Iterator(value: T): T = value
            fun <T> MutableIterator(value: T): T = value
            """,
            """
            fun factory(): String = Iterator<String>("value")
            fun mutableFactory(): Long = MutableIterator<Long>(7L)
            fun read(value: Iterator<Int>): Int = value.next()
            fun remove(value: MutableIterator<Int>) { value.remove() }
            fun iterator(value: Collection<Int>): Iterator<Int> = value.iterator()
            fun listIterator(value: List<Int>): Iterator<Int> = value.iterator()
            fun mutableIterator(value: MutableIterable<Int>): MutableIterator<Int> = value.iterator()
            fun sequenceIterator(value: Sequence<Int>): Iterator<Int> = value.iterator()
            """,
        ])
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        for name in ["Iterator", "MutableIterator"] {
            let rows = sema.symbols.lookupAll(fqName: ["kotlin", "collections", name].map(ctx.interner.intern))
            let nominal = try #require(rows.first { sema.symbols.symbol($0)?.kind == .interface })
            let factory = try #require(rows.first { sema.symbols.symbol($0)?.kind == .function })
            let signature = try #require(sema.symbols.functionSignature(for: factory))
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(sema.types.nominalTypeParameterSymbols(for: nominal).count == 1)
            #expect(signature.typeParameterSymbols != sema.types.nominalTypeParameterSymbols(for: nominal))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
        }
    }
}

@Suite
struct CollectionDeclarationIdentityTests {
    @Test(arguments: ["Collection", "MutableCollection", "Iterable"], ["count", "toList"])
    func missingMemberOnUnrelatedCollectionIsNotInvented(owner: String, member: String) throws {
        _ = try semaContext(from: """
        package shadows
        class \(owner)<T>(val item: T)
        fun invalid(s: \(owner)<Int>) = s.\(member)()
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: member)], includeStdlib: false)
    }

    @Test(arguments: ["Collection", "MutableCollection"])
    func unrelatedCollectionUsesDeclaredMembers(owner: String) throws {
        let ctx = try semaContext(from: """
        package shadows
        class \(owner)<T>(val item: T) {
            fun count(): String = "own-count"
            fun toList(): String = "own-list"
        }
        fun ownCount(s: \(owner)<Int>): String = s.count()
        fun ownList(s: \(owner)<Int>): String = s.toList()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["shadows", owner, member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
            })
        }
    }

    @Test
    func canonicalCollectionRetainsBundledOperations() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Collection<T>(val item: T)
        class MutableCollection<T>(val item: T)
        fun genuineCount(s: kotlin.collections.Collection<Int>): Int = s.count()
        fun genuineList(s: kotlin.collections.MutableCollection<Int>): List<Int> = s.toList()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["kotlin", "collections", member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
                    && sema.symbols.isSourceBackedSymbol($0.chosenCallee)
            })
        }
    }
}

@Suite
struct IterableDeclarationIdentityTests {
    @Test
    func unrelatedIterableUsesDeclaredMembers() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T) {
            fun count(): String = "own-count"
            fun toList(): String = "own-list"
        }
        fun ownCount(s: Iterable<Int>): String = s.count()
        fun ownList(s: Iterable<Int>): String = s.toList()
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["shadows", "Iterable", member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
            })
        }
    }

    @Test
    func canonicalIterableRetainsBundledOperations() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T)
        fun genuineCount(s: kotlin.collections.Iterable<Int>): Int = s.count()
        fun genuineList(s: kotlin.collections.Iterable<Int>): List<Int> = s.toList()
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for member in ["count", "toList"] {
            let fqName = ["kotlin", "collections", member].map(ctx.interner.intern)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == fqName
                    && sema.symbols.isSourceBackedSymbol($0.chosenCallee)
            })
        }
    }
}

@Suite
struct CollectionFactoryExpectedDeclarationTests {
    @Test
    func sourceFactoriesCannotAdoptUnrelatedGenericResultType() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Box<T>(val item:T)
        class Two<K,V>(val key:K,val value:V)
        fun a(): Box<Int> = listOfNotNull(1)
        fun b(): Box<Int> = listOfNotNull(1, 2)
        fun c(): Two<Int,String> = mutableMapOf(1 to "s")
        fun d(): Two<Int,String> = hashMapOf(1 to "s")
        fun e(): Two<Int,String> = linkedMapOf(1 to "s")
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0469").count == 5)
    }

    @Test
    func sourceFactoriesCanAdoptCompatibleCollectionResultTypes() throws {
        let ctx = try semaContext(from: """
        package shadows
        fun a(): List<Int> = listOfNotNull(1)
        fun b(): Collection<Int> = listOfNotNull(1, null, 2)
        fun c(): Iterable<Int> = listOfNotNull(3)
        fun d(): MutableMap<Int,String> = mutableMapOf(1 to "s")
        fun e(): HashMap<Int,String> = hashMapOf(2 to "t")
        fun f(): LinkedHashMap<Int,String> = linkedMapOf(3 to "u")
        fun g(): Map<Int,String> = mutableMapOf(4 to "v")
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let factories = Set(["listOfNotNull", "mutableMapOf", "hashMapOf", "linkedMapOf"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case let .call(callee, _, _, range) = ast.arena.exprs[index],
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  factories.contains(name),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 7)
        for call in calls {
            let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(selected))
            #expect(symbol.fqName.starts(with: ["kotlin", "collections"].map(ctx.interner.intern)))
            #expect(sema.symbols.isSourceBackedSymbol(selected))
        }
    }
}

@Suite
struct AbstractCollectionFactoryNominalAuthorityTests {
    enum Order: CaseIterable, Sendable {
        case factoryOnly
        case factoryThenClass
        case classThenFactory
    }

    private static let names = ["AbstractCollection", "AbstractMutableCollection", "AbstractList", "AbstractMutableList"]

    @Test(arguments: Order.allCases, [false, true])
    func factoriesNeverOwnAbstractCollectionClasses(order: Order, imported: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let pkg = ["kotlin", "collections"].map(interner.intern)
        let site = SourceRange(
            start: SourceLocation(file: FileID(rawValue: 1), offset: 0),
            end: SourceLocation(file: FileID(rawValue: 1), offset: 1)
        )
        let origin: SymbolFlags = imported ? [.importedLibrary] : []
        var factories: [String: SymbolID] = [:]
        var signatures: [String: FunctionSignature] = [:]
        var factoryParameters: [String: SymbolID] = [:]
        var classes: [String: SymbolID] = [:]
        var classParameters: [String: SymbolID] = [:]

        for name in Self.names {
            let internedName = interner.intern(name)
            let owner = pkg + [internedName]
            let parameterName = interner.intern("E")
            func defineFactory() {
                let factory = symbols.define(
                    kind: .function, name: internedName, fqName: owner,
                    declSite: imported ? nil : site, visibility: .public, flags: origin
                )
                // Model the old metadata spelling, where the factory binder
                // can occupy the class's otherwise unqualified E path.
                let parameter = symbols.define(
                    kind: .typeParameter, name: parameterName, fqName: owner + [parameterName],
                    declSite: imported ? nil : site, visibility: .private, flags: origin
                )
                symbols.setParentSymbol(factory, for: parameter)
                let argument = types.make(.typeParam(TypeParamType(symbol: parameter)))
                let signature = FunctionSignature(
                    parameterTypes: [argument], returnType: argument, typeParameterSymbols: [parameter]
                )
                symbols.setFunctionSignature(signature, for: factory)
                factories[name] = factory
                factoryParameters[name] = parameter
                signatures[name] = signature
            }
            func defineClass() {
                let nominal = symbols.define(
                    kind: .class, name: internedName, fqName: owner,
                    declSite: imported ? nil : site, visibility: .public, flags: origin.union(.abstractType)
                )
                let parameter = symbols.define(
                    kind: .typeParameter, name: parameterName,
                    fqName: owner + [interner.intern("$class\(nominal.rawValue)"), parameterName],
                    declSite: imported ? nil : site, visibility: .private, flags: origin
                )
                types.setNominalTypeParameterSymbols([parameter], for: nominal)
                classes[name] = nominal
                classParameters[name] = parameter
            }
            if order == .classThenFactory { defineClass() }
            defineFactory()
            if order == .factoryThenClass { defineClass() }
        }

        var priorConstructors: [String: SymbolID] = [:]
        for _ in 0 ..< 2 {
            phase.registerSyntheticCollectionStubs(
                symbols: symbols, types: types, interner: interner, bundledIndex: .empty
            )
            for name in Self.names {
                let path = pkg + [interner.intern(name)]
                let factory = try #require(factories[name])
                let factoryParameter = try #require(factoryParameters[name])
                let rows = symbols.lookupAll(fqName: path)
                #expect(rows.contains(factory))
                let classRows = rows.filter { symbols.symbol($0)?.kind == .class }
                try #require(classRows.count == 1)
                let nominal = classRows[0]
                #expect(symbols.lookupNominal(fqName: path) == nominal)
                #expect(symbols.symbol(nominal)?.flags.contains(.abstractType) == true)
                if let existing = classes[name] { #expect(nominal == existing) }
                let parameters = types.nominalTypeParameterSymbols(for: nominal)
                try #require(parameters.count == 1)
                #expect(parameters[0] != factoryParameter)
                if let existing = classParameters[name] { #expect(parameters[0] == existing) }
                #expect(types.nominalTypeParameterSymbols(for: factory).isEmpty)
                #expect(symbols.directSupertypes(for: factory).isEmpty)
                #expect(symbols.functionSignature(for: factory) == signatures[name])
                #expect(symbols.propertyType(for: factory) == nil)
                #expect(symbols.parentSymbol(for: factoryParameter) == factory)
                #expect(symbols.children(of: factory) == [factoryParameter])
                let constructors = symbols.lookupAll(fqName: path + [interner.intern("<init>")])
                try #require(constructors.count == 1)
                let constructor = try #require(constructors.first)
                let constructorInfo = try #require(symbols.symbol(constructor))
                #expect(constructorInfo.kind == .constructor)
                #expect(constructorInfo.flags == [.synthetic])
                #expect(constructorInfo.visibility == .protected)
                #expect(symbols.parentSymbol(for: constructor) == nominal)
                let ownerType = try #require(symbols.propertyType(for: nominal))
                #expect(symbols.functionSignature(for: constructor) == FunctionSignature(
                    receiverType: nil,
                    parameterTypes: [],
                    returnType: ownerType,
                    valueParameterSymbols: [],
                    valueParameterHasDefaultValues: [],
                    valueParameterIsVararg: [],
                    typeParameterSymbols: parameters,
                    classTypeParameterCount: 1
                ))
                if let prior = priorConstructors[name] {
                    #expect(constructor == prior)
                }
                priorConstructors[name] = constructor
            }
            for (child, parent) in [
                ("AbstractMutableCollection", "AbstractCollection"),
                ("AbstractList", "AbstractCollection"),
                ("AbstractMutableList", "AbstractMutableCollection"),
            ] {
                let childID = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern(child)]))
                let parentID = try #require(symbols.lookupNominal(fqName: pkg + [interner.intern(parent)]))
                #expect(symbols.directSupertypes(for: childID).contains(parentID))
                #expect(types.directNominalSupertypes(for: childID).contains(parentID))
            }
        }
    }

    @Test
    func ordinaryGenericFactoryCallsAndAbstractClassMemberCallsRemainDistinct() throws {
        let factories = Self.names.map { "fun <E> \($0)(value: E): E = value" }.joined(separator: "\n")
        let uses = Self.names.enumerated().flatMap { i, name in
            [
                "fun maker\(i)(): String = \(name)<String>(\"v\")",
                "fun member\(i)(value: \(name)<Int>): Boolean = value.isEmpty()",
            ]
        }.joined(separator: "\n")
        let ctx = try semaContext(from: ["package kotlin.collections\n" + factories, uses])
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        for name in Self.names {
            let path = ["kotlin", "collections", name].map(ctx.interner.intern)
            let rows = sema.symbols.lookupAll(fqName: path)
            let nominal = try #require(rows.first { sema.symbols.symbol($0)?.kind == .class })
            let factory = try #require(rows.first { sema.symbols.symbol($0)?.kind == .function })
            let signature = try #require(sema.symbols.functionSignature(for: factory))
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(sema.types.nominalTypeParameterSymbols(for: nominal).count == 1)
            #expect(signature.typeParameterSymbols != sema.types.nominalTypeParameterSymbols(for: nominal))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
        }
    }
}
