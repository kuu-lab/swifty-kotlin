@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension SymbolTableTests {
    @Test
    func testModuleIndexTracksAssignmentsWithoutDuplicatesOrStaleMembership() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let firstModule = interner.intern("First")
        let secondModule = interner.intern("Second")
        let first = symbols.define(kind: .function, name: interner.intern("a"),
                                   fqName: [interner.intern("a")], declSite: nil, visibility: .public)
        let second = symbols.define(kind: .class, name: interner.intern("B"),
                                    fqName: [interner.intern("B")], declSite: nil, visibility: .public)
        #expect(symbols.symbols(inModule: firstModule).isEmpty)
        symbols.setModuleFQN(firstModule, for: second)
        symbols.setModuleFQN(firstModule, for: first)
        symbols.setModuleFQN(firstModule, for: second)
        #expect(symbols.symbols(inModule: firstModule) == [second, first])
        let snapshot = symbols.symbols(inModule: firstModule)

        symbols.setModuleFQN(secondModule, for: second)
        #expect(symbols.symbols(inModule: firstModule) == [first])
        #expect(symbols.symbols(inModule: secondModule) == [second])
        #expect(symbols.moduleFQN(for: second) == secondModule)
        #expect(snapshot == [second, first])

        symbols.setModuleFQN(secondModule, for: first)
        #expect(symbols.symbols(inModule: firstModule).isEmpty)
        #expect(symbols.symbols(inModule: secondModule) == [second, first])
        symbols.setModuleFQN(firstModule, for: second)
        #expect(symbols.symbols(inModule: firstModule) == [second])
        #expect(symbols.symbols(inModule: secondModule) == [first])
    }

    @Test
    func testParentSymbolReturnsNilForUnset() {
        let symbols = SymbolTable()
        #expect(symbols.parentSymbol(for: SymbolID(rawValue: 0)) == nil)
    }

    @Test
    func testSetAndGetTypeParameterUpperBound() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let id = symbols.define(
            kind: .typeParameter,
            name: interner.intern("T"),
            fqName: [interner.intern("T")],
            declSite: nil,
            visibility: .public
        )
        symbols.setTypeParameterUpperBounds([types.anyType], for: id)
        #expect(symbols.typeParameterUpperBound(for: id) == types.anyType)
    }

    @Test
    func testSetTypeParameterUpperBoundsDeduplicatesBounds() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let id = symbols.define(
            kind: .typeParameter,
            name: interner.intern("T"),
            fqName: [interner.intern("T")],
            declSite: nil,
            visibility: .public
        )

        symbols.setTypeParameterUpperBounds([types.anyType, types.nullableAnyType, types.anyType], for: id)

        #expect(symbols.typeParameterUpperBounds(for: id) == [types.anyType, types.nullableAnyType])
    }

    @Test
    func testTypeParameterUpperBoundReturnsNilForUnset() {
        let symbols = SymbolTable()
        #expect(symbols.typeParameterUpperBound(for: SymbolID(rawValue: 0)) == nil)
    }

    @Test
    func testMemberExtensionOwnerAcrossAccessorPropertyAndFunctionRoutes() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let ownerKinds: [SymbolKind] = [.class, .interface, .enumClass, .object, .package]
        for (index, kind) in ownerKinds.enumerated() {
            func define(_ name: String, kind: SymbolKind, flags: SymbolFlags = []) -> SymbolID {
                let interned = interner.intern("\(index)-\(name)")
                return symbols.define(
                    kind: kind, name: interned, fqName: [interned],
                    declSite: nil, visibility: .public, flags: flags
                )
            }
            let owner = define("owner", kind: kind)
            let property = define("property", kind: .property, flags: .memberExtension)
            let accessor = define("accessor", kind: .function)
            let function = define("function", kind: .function, flags: .memberExtension)
            let alias = define("alias", kind: .function, flags: [.memberExtension, .extensionMemberAlias])
            let noReceiver = define("noReceiver", kind: .function, flags: .memberExtension)
            symbols.setParentSymbol(owner, for: property)
            symbols.setParentSymbol(property, for: accessor)
            for callee in [function, alias, noReceiver] {
                symbols.setParentSymbol(owner, for: callee)
            }
            let signature = FunctionSignature(
                receiverType: types.stringType, parameterTypes: [], returnType: types.unitType
            )
            symbols.setFunctionSignature(signature, for: function)
            symbols.setFunctionSignature(signature, for: alias)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.unitType), for: noReceiver)

            let expectedOwner: SymbolID? = kind == .package ? nil : owner
            #expect(symbols.memberExtensionOwnerSymbol(for: accessor) == expectedOwner)
            #expect(symbols.memberExtensionOwnerSymbol(for: property) == expectedOwner)
            #expect(symbols.memberExtensionOwnerSymbol(for: function) == expectedOwner)
            #expect(symbols.memberExtensionOwnerSymbol(for: alias) == nil)
            #expect(symbols.memberExtensionOwnerSymbol(for: noReceiver) == nil)
        }
    }

    @Test
    func testSetAndGetSourceFileID() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let id = symbols.define(kind: .class, name: interner.intern("C"), fqName: [interner.intern("C")], declSite: nil, visibility: .public)
        let fileID = FileID(rawValue: 42)
        symbols.setSourceFileID(fileID, for: id)
        #expect(symbols.sourceFileID(for: id) == fileID)
    }

    @Test
    func testSourceFileIDReturnsNilForUnset() {
        let symbols = SymbolTable()
        #expect(symbols.sourceFileID(for: SymbolID(rawValue: 0)) == nil)
    }
}

@Suite
struct BindingTableTests {
    @Test
    func testBindExprType() {
        let bindings = BindingTable()
        let types = TypeSystem()
        let expr = ExprID(rawValue: 0)
        let intType = types.make(.primitive(.int, .nonNull))
        bindings.bindExprType(expr, type: intType)
        #expect(bindings.exprTypes[expr] == intType)
    }

    @Test
    func testBindIdentifier() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 0)
        let sym = SymbolID(rawValue: 5)
        bindings.bindIdentifier(expr, symbol: sym)
        #expect(bindings.identifierSymbols[expr] == sym)
    }

    @Test
    func testBindCall() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 0)
        let binding = CallBinding(
            chosenCallee: SymbolID(rawValue: 1),
            substitutedTypeArguments: [],
            parameterMapping: [0: 0]
        )
        bindings.bindCall(expr, binding: binding)
        #expect(bindings.callBindings[expr] != nil)
        #expect(bindings.callBindings[expr]?.chosenCallee == SymbolID(rawValue: 1))
    }

    @Test
    func testBindDecl() {
        let bindings = BindingTable()
        let decl = DeclID(rawValue: 0)
        let sym = SymbolID(rawValue: 3)
        bindings.bindDecl(decl, symbol: sym)
        #expect(bindings.declSymbols[decl] == sym)
    }

    @Test
    func testMarkSuperCall() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 7)
        bindings.markSuperCall(expr)
        #expect(bindings.superCallExprs.contains(expr))
    }

    @Test
    func testMarkSuperCallIdempotent() {
        let bindings = BindingTable()
        let expr = ExprID(rawValue: 7)
        bindings.markSuperCall(expr)
        bindings.markSuperCall(expr)
        #expect(bindings.superCallExprs.count == 1)
    }

    @Test
    func testMultipleBindings() {
        let bindings = BindingTable()
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let stringType = types.stringType

        bindings.bindExprType(ExprID(rawValue: 0), type: intType)
        bindings.bindExprType(ExprID(rawValue: 1), type: stringType)

        #expect(bindings.exprTypes.count == 2)
        #expect(bindings.exprTypes[ExprID(rawValue: 0)] == intType)
        #expect(bindings.exprTypes[ExprID(rawValue: 1)] == stringType)
    }
}

@Suite
struct ScopeTests {
    @Test
    func testFilteredLookupSkipsOtherNamespacesWithoutMergingClassifierScopes() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let outer = ImportScope(parent: nil, symbols: symbols)
        let imported = ImportScope(parent: outer, symbols: symbols)
        let package = PackageScope(parent: imported, symbols: symbols)
        let name = interner.intern("Sink")
        let fallback = symbols.define(kind: .interface, name: name, fqName: [interner.intern("fallback"), name], declSite: nil, visibility: .public)
        let selected = symbols.define(kind: .interface, name: name, fqName: [interner.intern("selected"), name], declSite: nil, visibility: .public)
        let factory = symbols.define(kind: .function, name: name, fqName: [interner.intern("pkg"), name], declSite: nil, visibility: .public)
        outer.insert(fallback)
        imported.insert(selected)
        package.insert(factory)
        let scope: Scope = package
        let isClassifier: (SymbolID) -> Bool = { symbols.symbol($0)?.kind == .interface }
        #expect(scope.lookup(name) == [factory])
        #expect(scope.lookup(name, matching: isClassifier) == [selected])
        let local = symbols.define(kind: .interface, name: name, fqName: [interner.intern("local"), name], declSite: nil, visibility: .public)
        package.insert(local)
        #expect(scope.lookup(name, matching: isClassifier) == [local])
    }

    @Test
    func testLocalDeclarationRegistrationDistinguishesFirstDuplicateAndRedeclaration() {
        let interner = StringInterner()
        let scope = FileScope(parent: nil, symbols: SymbolTable())
        let name = interner.intern("local")
        let other = interner.intern("other")
        let first = ExprID(rawValue: 1)
        let second = ExprID(rawValue: 2)
        #expect(!scope.declaresLocalValueOrClassifier(named: name))
        #expect(!scope.registerLocalValueOrClassifierDeclaration(named: name, expression: first))
        #expect(scope.declaresLocalValueOrClassifier(named: name))
        #expect(!scope.registerLocalValueOrClassifierDeclaration(named: name, expression: first))
        #expect(scope.registerLocalValueOrClassifierDeclaration(named: name, expression: second))
        #expect(!scope.registerLocalValueOrClassifierDeclaration(named: name, expression: second))
        #expect(!scope.declaresLocalValueOrClassifier(named: other))
        #expect(!scope.registerLocalValueOrClassifierDeclaration(named: other, expression: first))
        #expect(scope.declaresLocalValueOrClassifier(named: other))
    }

    @Test
    func testDeferredScopesShareRegisteredTableWithBaseScope() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let packageName = interner.intern("pkg")
        let ownerName = interner.intern("Owner")
        let nestedName = interner.intern("Nested")
        let owner = symbols.define(
            kind: .class, name: ownerName, fqName: [packageName, ownerName],
            declSite: nil, visibility: .public
        )
        let receiver = types.make(.classType(ClassType(classSymbol: owner)))
        let packageScope = PackageMembersScope(
            parent: nil, symbols: symbols, packages: [(path: [packageName], include: { _ in true })]
        )
        let memberScope = ClassMemberScope(
            parent: nil, symbols: symbols, ownerSymbol: owner, thisType: receiver
        )
        #expect(memberScope.owner == owner)
        #expect(memberScope.receiverType == receiver)
        #expect(memberScope.deferredCandidates(for: nestedName).isEmpty)
        let nested = symbols.define(
            kind: .class, name: nestedName, fqName: [packageName, ownerName, nestedName],
            declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(owner, for: nested)
        #expect(packageScope.lookup(ownerName) == [owner])
        #expect(memberScope.lookup(nestedName) == [nested])
        packageScope.insert(owner)
        memberScope.insert(nested)
        #expect(packageScope.lookup(ownerName) == [owner])
        #expect(memberScope.lookup(nestedName) == [nested])
    }

    @Test
    func testBaseScopeLookupReturnsLocalSymbol() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let scope = FileScope(parent: nil, symbols: symbols)

        let name = interner.intern("x")
        let id = symbols.define(kind: .local, name: name, fqName: [name], declSite: nil, visibility: .internal)
        scope.insert(id)

        let result = scope.lookup(name)
        #expect(result == [id])
    }

    @Test
    func testBaseScopeLookupDelegatesToParent() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let parent = FileScope(parent: nil, symbols: symbols)
        let child = FunctionScope(parent: parent, symbols: symbols)

        let name = interner.intern("x")
        let id = symbols.define(kind: .local, name: name, fqName: [name], declSite: nil, visibility: .internal)
        parent.insert(id)

        let result = child.lookup(name)
        #expect(result == [id])
    }

    @Test
    func testBaseScopeLocalShadowsParent() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let parent = FileScope(parent: nil, symbols: symbols)
        let child = FunctionScope(parent: parent, symbols: symbols)

        let name = interner.intern("x")
        let parentID = symbols.define(kind: .local, name: name, fqName: [interner.intern("outer"), name], declSite: nil, visibility: .internal)
        let childID = symbols.define(kind: .local, name: name, fqName: [interner.intern("inner"), name], declSite: nil, visibility: .internal)
        parent.insert(parentID)
        child.insert(childID)

        let result = child.lookup(name)
        #expect(result == [childID])
    }

    @Test
    func testBaseScopeLookupReturnsEmptyForUnknown() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let scope = FileScope(parent: nil, symbols: symbols)
        #expect(scope.lookup(interner.intern("unknown")) == [])
    }

    @Test
    func testInsertWithAlias() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let scope = ImportScope(parent: nil, symbols: symbols)

        let originalName = interner.intern("Original")
        let alias = interner.intern("Alias")
        let id = symbols.define(kind: .class, name: originalName, fqName: [originalName], declSite: nil, visibility: .public)
        scope.insertWithAlias(id, asName: alias)

        #expect(scope.lookup(alias) == [id])
        #expect(scope.lookup(originalName) == [])
    }

    @Test
    func testInsertDeduplicates() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let scope = FileScope(parent: nil, symbols: symbols)

        let name = interner.intern("x")
        let id = symbols.define(kind: .local, name: name, fqName: [name], declSite: nil, visibility: .internal)
        scope.insert(id)
        scope.insert(id)

        #expect(scope.lookup(name) == [id])
    }

    @Test
    func testClassMemberScopeReceiverType() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let ownerSym = symbols.define(kind: .class, name: interner.intern("C"), fqName: [interner.intern("C")], declSite: nil, visibility: .public)
        let thisType = types.make(.classType(ClassType(classSymbol: ownerSym)))

        let scope = ClassMemberScope(parent: nil, symbols: symbols, ownerSymbol: ownerSym, thisType: thisType)
        #expect(scope.receiverType == thisType)
        #expect(scope.owner == ownerSym)
    }

    @Test
    func testClassMemberScopeNilReceiverType() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let ownerSym = symbols.define(kind: .object, name: interner.intern("O"), fqName: [interner.intern("O")], declSite: nil, visibility: .public)
        let scope = ClassMemberScope(parent: nil, symbols: symbols, ownerSymbol: ownerSym, thisType: nil)
        #expect(scope.receiverType == nil)
    }

    @Test
    func testInsertWithInvalidIDIsNoOp() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let scope = FileScope(parent: nil, symbols: symbols)
        scope.insert(SymbolID.invalid)
        #expect(scope.lookup(interner.intern("anything")).isEmpty,
                "inserting SymbolID.invalid must leave scope state unchanged")
    }
}

@Suite
struct SemaModuleTests {
    @Test
    func testSemaModuleInit() {
        let (sema, symbols, types, _) = makeSemaModule()
        #expect(sema.symbols === symbols)
        #expect(sema.types === types)
        #expect(sema.bindings.exprTypes.isEmpty)
        #expect(sema.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func testSemaModuleImportedInlineFunctionsDefault() {
        let (sema, _, _, _) = makeSemaModule()
        #expect(sema.importedInlineFunctions.isEmpty)
    }
}

@Suite
struct FunctionSignatureTests {
    @Test
    func testFunctionSignatureDefaults() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sig = FunctionSignature(parameterTypes: [intType], returnType: intType)
        #expect(sig.receiverType == nil)
        #expect(sig.isSuspend == false)
        #expect(sig.valueParameterSymbols.isEmpty)
        #expect(sig.valueParameterHasDefaultValues.isEmpty)
        #expect(sig.valueParameterIsVararg.isEmpty)
        #expect(sig.typeParameterSymbols.isEmpty)
        #expect(sig.reifiedTypeParameterIndices.isEmpty)
        #expect(sig.typeParameterUpperBounds.isEmpty)
    }

    @Test
    func testFunctionSignatureFullInit() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let sig = FunctionSignature(
            receiverType: intType,
            parameterTypes: [intType],
            returnType: intType,
            isSuspend: true,
            valueParameterSymbols: [SymbolID(rawValue: 0)],
            valueParameterHasDefaultValues: [true],
            valueParameterIsVararg: [false],
            typeParameterSymbols: [SymbolID(rawValue: 1)],
            reifiedTypeParameterIndices: [0],
            typeParameterUpperBounds: [intType]
        )
        #expect(sig.receiverType == intType)
        #expect(sig.isSuspend)
        #expect(sig.valueParameterSymbols.count == 1)
        #expect(sig.valueParameterHasDefaultValues == [true])
        #expect(sig.valueParameterIsVararg == [false])
        #expect(sig.typeParameterSymbols.count == 1)
        #expect(sig.reifiedTypeParameterIndices == [0])
        #expect(sig.typeParameterUpperBounds == [intType])
    }

    @Test
    func testFunctionSignatureRetainsMultipleUpperBoundsList() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let boolType = types.make(.primitive(.boolean, .nonNull))
        let sig = FunctionSignature(
            parameterTypes: [intType],
            returnType: intType,
            typeParameterSymbols: [SymbolID(rawValue: 1), SymbolID(rawValue: 2)],
            typeParameterUpperBoundsList: [[intType, boolType], []]
        )

        #expect(sig.typeParameterUpperBoundsList == [[intType, boolType], []])
        #expect(sig.typeParameterUpperBounds == [intType, nil])
    }
}

@Suite
struct CallBindingTests {
    @Test
    func testCallBindingInit() {
        let types = TypeSystem()
        let intType = types.make(.primitive(.int, .nonNull))
        let binding = CallBinding(
            chosenCallee: SymbolID(rawValue: 0),
            substitutedTypeArguments: [intType],
            parameterMapping: [0: 0, 1: 1]
        )
        #expect(binding.chosenCallee == SymbolID(rawValue: 0))
        #expect(binding.substitutedTypeArguments == [intType])
        #expect(binding.parameterMapping == [0: 0, 1: 1])
    }
}

extension SymbolTableTests {
    @Test(arguments: [false, true])
    func testClassAndFactoryCoexistAndDuplicateClassReusesClassifier(factoryFirst: Bool) {
        let kinds: [SymbolKind] = [.class, .interface, .object, .enumClass, .annotationClass, .typeAlias]
        for nominalKind in kinds {
            let interner = StringInterner()
            let symbols = SymbolTable()
            let name = interner.intern("Foo")
            let fqName = [interner.intern("dup"), name]
            func define(_ kind: SymbolKind) -> SymbolID {
                symbols.define(kind: kind, name: name, fqName: fqName, declSite: nil, visibility: .public)
            }
            let first = define(factoryFirst ? .function : nominalKind)
            let second = define(factoryFirst ? nominalKind : .function)
            let classifier = factoryFirst ? second : first
            #expect(first != second)
            #expect(define(nominalKind) == classifier)
            #expect(symbols.lookupAll(fqName: fqName) == [first, second])
            // A type alias is deliberately not one of the nominal lookup kinds.
            #expect(symbols.lookupNominal(fqName: fqName) == (nominalKind == .typeAlias ? first : classifier))
            for nonOverloadable in [SymbolKind.field, .backingField, .local, .label] {
                #expect(define(nonOverloadable) == first)
            }
            #expect(symbols.lookupAll(fqName: fqName) == [first, second])
        }
    }
}
