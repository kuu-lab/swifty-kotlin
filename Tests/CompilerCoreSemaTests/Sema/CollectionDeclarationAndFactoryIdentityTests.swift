@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
                #expect(constructors.contains { symbols.parentSymbol(for: $0) == nominal })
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
