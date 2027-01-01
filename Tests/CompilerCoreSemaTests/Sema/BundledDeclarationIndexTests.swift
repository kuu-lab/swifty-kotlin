@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct BundledDeclarationIndexTests {
    @Test
    func semaModuleInitializersPreserveDefaultAndExplicitState() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let bindings = BindingTable()
        let diagnostics = DiagnosticEngine()
        let interner = StringInterner()
        let store = ImportedInlineFunctionStore()
        let owner = intern(["test", "Owner"], interner)
        let name = interner.intern("member")
        let index = BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: owner, name: name, arity: 1)])

        let defaults = SemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics)
        let secondDefaults = SemaModule(symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics)
        let explicit = SemaModule(
            symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics,
            interner: interner, nameBasedDestructuringMode: .complete, importedInlineFunctions: store
        )
        let indexed = SemaModule(
            symbols: symbols, types: types, bindings: bindings, diagnostics: diagnostics,
            interner: interner, importedInlineFunctions: store,
            nameBasedDestructuringMode: .complete, bundledIndex: index
        )

        for module in [defaults, secondDefaults, explicit, indexed] {
            #expect(module.symbols === symbols)
            #expect(module.types === types)
            #expect(module.bindings === bindings)
            #expect(module.diagnostics === diagnostics)
            #expect(module.wellKnownSymbols.collectionFactory(for: SymbolID(rawValue: 1)) == nil)
        }
        #expect(defaults.interner == nil)
        #expect(defaults.nameBasedDestructuringMode == .disabled)
        #expect(defaults.importedInlineFunctions !== secondDefaults.importedInlineFunctions)
        #expect(!defaults.bundledIndex.contains(ownerFQName: owner, name: name, arity: 1))
        #expect(!secondDefaults.bundledIndex.contains(ownerFQName: owner, name: name, arity: 1))
        #expect(explicit.interner === interner)
        #expect(indexed.interner === interner)
        #expect(explicit.nameBasedDestructuringMode == .complete)
        #expect(indexed.nameBasedDestructuringMode == .complete)
        #expect(explicit.importedInlineFunctions === store)
        #expect(indexed.importedInlineFunctions === store)
        #expect(!explicit.bundledIndex.contains(ownerFQName: owner, name: name, arity: 1))
        #expect(indexed.bundledIndex.contains(ownerFQName: owner, name: name, arity: 1))
    }

    @Test
    func nameLookupRecognizesDefaultArgumentCallArities() {
        let interner = StringInterner()
        let owner = intern(["kotlinx", "coroutines", "flow", "Flow"], interner)
        let retry = interner.intern("retry")
        let index = BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: owner, name: retry, arity: 2)])
        #expect(index.contains(ownerFQName: owner, name: retry))
        #expect(!index.contains(ownerFQName: owner, name: retry, arity: 1))
        #expect(!index.contains(ownerFQName: owner, name: interner.intern("missing")))
        #expect(!index.contains(ownerFQName: intern(["other"], interner), name: retry))
    }

    @Test
    func astBuildQualifiesSamePackageNestedReceiverPaths() throws {
        let (ast, ctx) = try buildBundledAST(
            """
            package kotlin.collections

            class Outer {
                class Inner
            }

            fun Outer.Inner.touch(count: Int) {}
            """
        )

        let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let qualifiedOwner = intern(["kotlin", "collections", "Outer", "Inner"], ctx.interner)
        let unqualifiedOwner = intern(["Outer", "Inner"], ctx.interner)
        let touch = ctx.interner.intern("touch")

        #expect(index.contains(owner: qualifiedOwner, name: touch, arity: 1))
        #expect(!index.contains(owner: unqualifiedOwner, name: touch, arity: 1))
    }

    @Test
    func astBuildCollectsNestedInterfaceMembers() throws {
        let (ast, ctx) = try buildBundledAST(
            """
            package kotlin.collections

            class Outer {
                interface Cursor {
                    fun advance()
                }
            }
            """
        )

        let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let owner = intern(["kotlin", "collections", "Outer", "Cursor"], ctx.interner)
        let advance = ctx.interner.intern("advance")

        #expect(index.contains(owner: owner, name: advance, arity: 0))
    }

    @Test
    func sourceExtensionQueryRejectsOtherMatchingDeclarationForms() throws {
        let (ast, ctx) = try buildBundledAST("""
            package demo

            interface Receiver {
                fun member()
                fun shared()
            }
            class Owner {
                fun Receiver.memberExtension() {}
            }
            val Receiver.extensionProperty: Int get() = 0
            fun Receiver.shared() {}
            fun Receiver.extensionFunction(value: Int) {}
            """)
        let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
        let owner = intern(["demo", "Receiver"], ctx.interner)

        #expect(index.contains(owner: owner, name: ctx.interner.intern("member"), arity: 0))
        #expect(index.contains(owner: owner, name: ctx.interner.intern("extensionProperty"), arity: 0))
        #expect(index.containsSourceTopLevelFunctionExtension(ownerFQName: owner, name: ctx.interner.intern("shared"), arity: 0))
        #expect(index.containsSourceTopLevelFunctionExtension(ownerFQName: owner, name: ctx.interner.intern("extensionFunction"), arity: 1))
        #expect(!index.containsSourceTopLevelFunctionExtension(ownerFQName: owner, name: ctx.interner.intern("extensionFunction"), arity: 0))
        for name in ["member", "memberExtension", "extensionProperty"] {
            #expect(!index.containsSourceTopLevelFunctionExtension(ownerFQName: owner, name: ctx.interner.intern(name), arity: 0))
        }
    }

    @Test
    func symbolTableBuildUsesInterfaceReceiverFQName() throws {
        let sourceManager = SourceManager()
        let fileID = sourceManager.addFile(path: "__bundled_interface.kt", contents: Data("".utf8), origin: .bundledStdlib)
        let range = SourceRange(
            start: SourceLocation(file: fileID, offset: 0),
            end: SourceLocation(file: fileID, offset: 0)
        )
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let interfaceName = interner.intern("Cursor")
        let ownerFQName = intern(["kotlin", "collections", "Cursor"], interner)
        let interfaceID = symbols.define(
            kind: .interface,
            name: interfaceName,
            fqName: ownerFQName,
            declSite: range,
            visibility: .public
        )
        let functionName = interner.intern("advance")
        let functionID = symbols.define(
            kind: .function,
            name: functionName,
            fqName: intern(["kotlin", "collections", "advance"], interner),
            declSite: range,
            visibility: .public
        )
        let receiverType = types.make(.classType(ClassType(classSymbol: interfaceID)))
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: [],
                returnType: types.unitType
            ),
            for: functionID
        )

        let index = BundledDeclarationIndex.build(
            sourceManager: sourceManager,
            symbols: symbols,
            types: types
        )

        #expect(index.contains(owner: ownerFQName, name: functionName, arity: 0))
    }

    @Test
    func fullSemaSkipsSyntheticStubsCoveredByBundledKotlinCollectionsSource() throws {
        let ctx = try semaContext(from: """
            fun useBundledListHOFs(values: List<Int>): Boolean {
                val joined = values.joinToString(",") { it.toString() }
                return values.count { it > 0 } > 0 &&
                    values.any { it > 1 } &&
                    values.all { it >= 0 } &&
                    joined.isNotEmpty()
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected bundled collection HOFs to type-check, got: \(ctx.diagnostics.diagnostics)"
        )
        let sema = try #require(ctx.sema)
        let coroutinesPackage = intern(["kotlinx", "coroutines"], ctx.interner)
        let handleCoroutineException = ctx.interner.intern("handleCoroutineException")
        let handleCoroutineExceptionFunctions = matchingFunctions(
            owner: coroutinesPackage,
            name: handleCoroutineException,
            arity: 2,
            sema: sema
        )
        #expect(
            handleCoroutineExceptionFunctions.contains {
                guard let symbol = sema.symbols.symbol($0), !symbol.flags.contains(.synthetic) else {
                    return false
                }
                return sourcePath(for: $0, sema: sema, ctx: ctx)?.hasSuffix("CoroutineExceptionHandlerApi.kt") == true
            },
            "Expected handleCoroutineException to resolve to its bundled Kotlin source declaration"
        )
        #expect(
            !handleCoroutineExceptionFunctions.contains {
                sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
            },
            "Expected the bundled handleCoroutineException declaration to suppress its synthetic stub"
        )
        #expect(
            !ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("handleCoroutineException")
            },
            "Expected no duplicate synthetic declaration warning for handleCoroutineException"
        )
        let listOwner = intern(["kotlin", "collections", "List"], ctx.interner)
        let iterableOwner = intern(["kotlin", "collections", "Iterable"], ctx.interner)
        let collectionsPackage = intern(["kotlin", "collections"], ctx.interner)
        let bundledPath = "__bundled_kotlin/collections/ListSearchHOF.kt"

        for member in ["count", "any", "all"] {
            let name = ctx.interner.intern(member)
            let bundledMembers = matchingExtensionFunctions(
                packageFQName: collectionsPackage,
                receiverOwner: listOwner,
                name: name,
                arity: 1,
                sema: sema
            )
            #expect(
                bundledMembers.contains {
                    guard let symbol = sema.symbols.symbol($0),
                          !symbol.flags.contains(.synthetic)
                    else {
                        return false
                    }
                    return sourcePath(for: $0, sema: sema, ctx: ctx) == bundledPath
                },
                "Expected List.\(member)(predicate) from bundled Kotlin source"
            )
            #expect(
                !matchingFunctions(
                    owner: listOwner,
                    name: name,
                    arity: 1,
                    sema: sema
                ).contains {
                    sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
                },
                "Expected no synthetic List.\(member)(predicate) stub"
            )
        }

        for (member, linkName) in [("any", runtimeABIName(.iterableAny)), ("all", runtimeABIName(.iterableAll))] {
            let name = ctx.interner.intern(member)
            let syntheticPredicateMembers = matchingFunctions(
                owner: iterableOwner,
                name: name,
                arity: 1,
                sema: sema
            ).filter {
                sema.symbols.symbol($0)?.flags.contains(.synthetic) == true &&
                    sema.symbols.externalLinkName(for: $0) == linkName
            }
            #expect(
                syntheticPredicateMembers.isEmpty,
                "Expected bundled List.\(member)(predicate) to suppress \(linkName)"
            )
        }

        let anyZeroArgSynthetic = matchingFunctions(
            owner: iterableOwner,
            name: ctx.interner.intern("any"),
            arity: 0,
            sema: sema
        ).contains {
            sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
        }
        #expect(!anyZeroArgSynthetic, "Expected Iterable.any() synthetic stub to be removed")

        let syntheticCountLinks = sema.symbols.allSymbols().filter { symbol in
            guard let linkName = sema.symbols.externalLinkName(for: symbol.id) else {
                return false
            }
            return hasRemovedRuntimeOperation(linkName, .iterableCount)
                || hasRemovedRuntimeOperation(linkName, .listCount)
        }
        #expect(syntheticCountLinks.isEmpty, "Expected no synthetic collection count stub link")

        let joinToStringName = ctx.interner.intern("joinToString")

        let listJoinDefaults = matchingFunctions(
            owner: listOwner,
            name: joinToStringName,
            arity: 3,
            sema: sema
        ).filter {
            sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
        }
        #expect(
            listJoinDefaults.isEmpty,
            "Expected bundled List.joinToString to suppress the synthetic default stub"
        )

        let iterableJoinDefaults = matchingFunctions(
            owner: iterableOwner,
            name: joinToStringName,
            arity: 3,
            sema: sema
        ).filter {
            sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
        }
        #expect(
            iterableJoinDefaults.isEmpty,
            "Expected bundled Iterable.joinToString to suppress the synthetic default stub"
        )

        let listJoinTransforms = matchingFunctions(
            owner: listOwner,
            name: joinToStringName,
            arity: 4,
            sema: sema
        ).filter {
            sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
        }
        #expect(
            listJoinTransforms.isEmpty,
            "Expected bundled Iterable.joinToString transform overloads to replace List synthetic stubs"
        )
    }

    @Test
    func fullSemaSkipsSyntheticHandleCoroutineExceptionWhenBundledSourceExists() throws {
        let ctx = try semaContext(from: """
            import kotlin.coroutines.CoroutineContext
            import kotlinx.coroutines.InternalCoroutinesApi
            import kotlinx.coroutines.handleCoroutineException

            @OptIn(InternalCoroutinesApi::class)
            fun useBundledHandleCoroutineException(context: CoroutineContext, exception: Throwable) {
                handleCoroutineException(context, exception)
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)

        let duplicateStubDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("handleCoroutineException")
        }
        #expect(
            duplicateStubDiagnostics.isEmpty,
            "Expected the bundled handleCoroutineException declaration to suppress its synthetic stub"
        )

        let sema = try #require(ctx.sema)
        let coroutinesPackage = intern(["kotlinx", "coroutines"], ctx.interner)
        let declarations = matchingFunctions(
            owner: coroutinesPackage,
            name: ctx.interner.intern("handleCoroutineException"),
            arity: 2,
            sema: sema
        )
        #expect(!declarations.isEmpty, "Expected the bundled handleCoroutineException declaration")
        #expect(
            declarations.allSatisfy { sema.symbols.symbol($0)?.flags.contains(.synthetic) != true },
            "Expected no synthetic handleCoroutineException declaration alongside bundled source"
        )
    }

    @Test
    func syntheticBundledOverlapDiagnosticWarnsForGuardLeaks() throws {
        let (ast, ctx) = try buildBundledAST(
            """
            package kotlin.collections

            interface List<T> {
                fun any(predicate: (T) -> Boolean): Boolean
            }
            """
        )
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let listOwner = intern(["kotlin", "collections", "List"], ctx.interner)
        let listName = ctx.interner.intern("List")
        let anyName = ctx.interner.intern("any")
        let listSymbol = symbols.define(
            kind: .interface,
            name: listName,
            fqName: listOwner,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        let listType = types.make(.classType(ClassType(classSymbol: listSymbol)))
        let anySymbol = symbols.define(
            kind: .function,
            name: anyName,
            fqName: listOwner + [anyName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(listSymbol, for: anySymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: listType,
                parameterTypes: [types.anyType],
                returnType: types.booleanType
            ),
            for: anySymbol
        )

        let bundledIndex = BundledDeclarationIndex.build(
            ast: ast,
            sourceManager: ctx.sourceManager,
            interner: ctx.interner
        )
        bundledIndex.warnSyntheticOverlaps(
            symbols: symbols,
            types: types,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner
        )

        let descriptor = DiagnosticRegistry.lookup("KSWIFTK-SEMA-0102")
        #expect(descriptor?.defaultSeverity == .warning)
        let warnings = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102")
        #expect(warnings.count == 1)
        #expect(warnings.first?.severity == .warning)
        #expect(warnings.first?.message.contains("Synthetic stub 'any'") == true)
        #expect(warnings.first?.message.contains("'kotlin.collections.List' (arity 1)") == true)
    }

    @Test
    func syntheticAnnotationOverrideDoesNotMaskBundledOverlap() {
        let (sema, symbols, types, interner) = makeSemaModule()
        let ownerName = interner.intern("Marker")
        let ownerPath = [interner.intern("kotlin"), ownerName]
        let owner = symbols.define(
            kind: .annotationClass, name: ownerName, fqName: ownerPath, declSite: nil, visibility: .public
        )
        let name = interner.intern("toString")
        let member = symbols.define(
            kind: .function, name: name, fqName: ownerPath + [name], declSite: nil,
            visibility: .public, flags: [.synthetic, .overrideMember]
        )
        symbols.setParentSymbol(owner, for: member)
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: types.make(.classType(ClassType(classSymbol: owner))),
            parameterTypes: [], returnType: types.stringType
        ), for: member)

        let index = BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: ownerPath, name: name, arity: 0)])
        index.warnSyntheticOverlaps(symbols: symbols, types: types, diagnostics: sema.diagnostics, interner: interner)
        #expect(sema.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }.count == 1)
    }

    @Test
    func syntheticAliasMatchingSourceMemberEmitsNoWarning() throws {
        try checkSyntheticAlias(expectedWarningCount: 0)
    }

    @Test(arguments: ["Pair", "Duo"])
    func generatedGenericDataClassCopyAndBundledExtensionCoexist(owner: String) throws {
        let path = "/tmp/bundled-pair-\(UUID().uuidString).kt"
        let user = "/tmp/use-bundled-pair-\(UUID().uuidString).kt"
        let ctx = makeCompilationContext(inputs: [path, user], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
        package kotlin
        data class \(owner)<out A, out B>(val first: A, val second: B)
        fun <Y, X> \(owner)<X, Y>.copy(first: X = this.first, second: Y = this.second): \(owner)<X, Y> =
            \(owner)(first, second)
        """.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: user, contents: Data("""
        import kotlin.copy as copyExtension
        fun nominal(p: \(owner)<Int, String>): \(owner)<Int, String> = p.copy(2, "two")
        fun topLevel(p: \(owner)<Int, String>): \(owner)<Int, String> = p.copyExtension(3, "three")
        """.utf8))
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let nominal = try #require(ctx.symbol("kotlin.\(owner).copy"))
        let extensionSymbol = try #require(ctx.symbol("kotlin.copy"))
        let nominalSignature = try #require(sema.symbols.functionSignature(for: nominal))
        let extensionSignature = try #require(sema.symbols.functionSignature(for: extensionSymbol))
        #expect(sema.symbols.symbol(nominal)?.flags.contains(.synthetic) == true)
        #expect(sema.symbols.isGeneratedDataClassCopy(nominal))
        #expect(nominalSignature.classTypeParameterCount == 2)
        #expect(extensionSignature.classTypeParameterCount == 0)
        #expect(Set(nominalSignature.typeParameterSymbols).isDisjoint(with: extensionSignature.typeParameterSymbols))
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102").allSatisfy { !$0.message.contains("'copy'") })
        let module = try #require(ctx.kir)
        for (function, expectedCallee) in [("nominal", nominal), ("topLevel", extensionSymbol)] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == expectedCallee
            })
        }
    }

    @Test(arguments: ["Pair", "Duo"])
    func jvmProducerIndexedUserCopiesRetainDistinctDataClassAndExtensionOwners(owner: String) throws {
        let ctx = makeCompilationContext(inputs: [], emit: .jvmJar, includeStdlib: false, stdlibOnly: true)
        let ownerFile = ctx.sourceManager.addFile(path: "Tuples.kt", contents: Data("""
        package kotlin
        data class \(owner)<out A, out B>(val first: A, val second: B)
        """.utf8), origin: .user)
        let extensionFile = ctx.sourceManager.addFile(path: "PairCopy.kt", contents: Data("""
        package kotlin
        fun <A, B> \(owner)<A, B>.copy(first: A = this.first, second: B = this.second): \(owner)<A, B> =
            \(owner)(first, second)
        """.utf8), origin: .user)
        // Real JVM producer uses user-origin compilation sources. Run only
        // these two source files, not the stock JVM preparation/injection path.
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        try SemaPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let nominal = try #require(ctx.symbol("kotlin.\(owner).copy"))
        let extensionSymbol = try #require(ctx.symbol("kotlin.copy"))
        #expect(sema.symbols.isGeneratedDataClassCopy(nominal))
        #expect(sema.symbols.symbol(nominal)?.declSite?.start.file == ownerFile)
        #expect(sema.symbols.symbol(extensionSymbol)?.declSite?.start.file == extensionFile)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102").allSatisfy { !$0.message.contains("'copy'") })
    }

    @Test(arguments: ["equivalent", "other-owner", "three-binders", "non-generic", "same-bound", "imported-extension",
                      "wrong-shape", "wrong-default", "wrong-bound", "user-extension", "user-owner",
                      "non-data-owner", "unmarked", "imported-stub", "member-extension", "competing-nominal", "distinct-extension",
                      "producer-equivalent", "producer-owner-only", "producer-extension-only", "producer-none", "producer-wrong-shape"])
    func generatedDataClassCopyOnlySuppressesItsBundledEquivalent(shape: String) {
        let sourceManager = SourceManager()
        let classFile = sourceManager.addFile(path: "__bundled/Tuples.kt", contents: Data(), origin: shape == "user-owner" || shape.hasPrefix("producer-") ? .user : .bundledStdlib)
        let extensionFile = sourceManager.addFile(
            path: "PairCopy.kt",
            contents: Data(),
            origin: shape == "user-extension" || shape.hasPrefix("producer-") ? .user : .bundledStdlib
        )
        func site(_ file: FileID) -> SourceRange {
            let start = SourceLocation(file: file, offset: 0)
            return SourceRange(start: start, end: start)
        }

        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let pairName = shape == "other-owner" ? "Duo" : "Pair"
        let pairFQName = intern(["kotlin", pairName], interner)
        let pairSymbol = symbols.define(
            kind: .class,
            name: interner.intern(pairName),
            fqName: pairFQName,
            declSite: site(classFile),
            visibility: .public,
            flags: shape == "non-data-owner" ? [] : [.dataType]
        )
        let copyName = interner.intern("copy")
        let extensionFQName = intern(["kotlin", "copy"], interner)
        func binder(_ name: String, owner: [InternedString], file: FileID) -> SymbolID {
            let name = interner.intern(name)
            return symbols.define(
                kind: .typeParameter, name: name, fqName: owner + [name],
                declSite: site(file), visibility: .private
            )
        }
        let binderCount = shape == "three-binders" ? 3 : (shape == "non-generic" ? 0 : 2)
        let classBinders = (0..<binderCount).map { binder("T\($0)", owner: pairFQName, file: classFile) }
        let extensionBinders = (0..<binderCount).map { binder("U\($0)", owner: extensionFQName, file: extensionFile) }
        if shape == "same-bound" {
            symbols.setTypeParameterUpperBounds([types.anyType], for: classBinders[0])
        }
        if shape == "same-bound" || shape == "wrong-bound" {
            let bound = types.anyType
            symbols.setTypeParameterUpperBounds([bound], for: extensionBinders[0])
        }
        func parameterTypes(_ binders: [SymbolID]) -> [TypeID] {
            binders.map { types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))) }
        }
        func receiver(_ parameters: [TypeID]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: pairSymbol, args: parameters.map(TypeArg.invariant))))
        }
        let memberParameters = classBinders.isEmpty ? [types.intType] : parameterTypes(classBinders)
        let extensionParameters = extensionBinders.isEmpty ? [types.intType] : parameterTypes(extensionBinders)
        let memberReceiver = receiver(parameterTypes(classBinders))
        let extensionReceiver = receiver(parameterTypes(extensionBinders))
        let defaults = Array(repeating: true, count: memberParameters.count)
        let importedExtension = shape == "imported-extension" || shape == "imported-stub"
        let sourceExtension = symbols.define(
            kind: .function, name: copyName, fqName: extensionFQName,
            declSite: importedExtension ? nil : site(extensionFile), visibility: .public,
            flags: importedExtension ? [.synthetic, .importedLibrary]
                : (shape == "member-extension" ? [.memberExtension] : [])
        )
        // Source header collection uses this receiver edge even for a
        // top-level extension; it is not the lexical declaration owner.
        symbols.setParentSymbol(pairSymbol, for: sourceExtension)
        if importedExtension {
            symbols.markImportedStdlibSymbol(sourceExtension)
            if shape == "imported-extension" {
                symbols.setExternalLinkName("compiled_copy", for: sourceExtension)
            }
        }
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: extensionReceiver,
                parameterTypes: ["wrong-shape", "producer-wrong-shape"].contains(shape) ? Array(extensionParameters.reversed()) : extensionParameters,
                returnType: extensionReceiver,
                valueParameterHasDefaultValues: shape == "wrong-default" ? Array(repeating: false, count: memberParameters.count) : defaults,
                // Binder declaration order is not receiver argument order.
                typeParameterSymbols: Array(extensionBinders.reversed())
            ),
            for: sourceExtension
        )

        let syntheticMember = symbols.define(
            kind: .function, name: copyName, fqName: pairFQName + [copyName],
            declSite: site(classFile), visibility: .public, flags: [.synthetic]
        )
        symbols.setParentSymbol(pairSymbol, for: syntheticMember)
        if shape != "unmarked" { symbols.recordGeneratedDataClassCopy(syntheticMember) }
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: memberReceiver, parameterTypes: memberParameters, returnType: memberReceiver,
                valueParameterHasDefaultValues: defaults,
                typeParameterSymbols: classBinders, classTypeParameterCount: classBinders.count
            ),
            for: syntheticMember
        )

        if shape == "competing-nominal" {
            let other = symbols.define(
                kind: .function, name: copyName, fqName: pairFQName + [copyName],
                declSite: site(classFile), visibility: .public
            )
            symbols.setParentSymbol(pairSymbol, for: other)
            symbols.setFunctionSignature(
                FunctionSignature(receiverType: memberReceiver, parameterTypes: memberParameters, returnType: memberReceiver),
                for: other
            )
        }
        if shape == "distinct-extension" {
            let other = symbols.define(
                kind: .function, name: copyName, fqName: extensionFQName,
                declSite: site(extensionFile), visibility: .public
            )
            symbols.setFunctionSignature(
                FunctionSignature(receiverType: extensionReceiver, parameterTypes: Array(extensionParameters.reversed()),
                                  returnType: extensionReceiver, valueParameterHasDefaultValues: defaults,
                                  typeParameterSymbols: extensionBinders),
                for: other
            )
        }
        let indexedUserSourceFiles: Set<FileID> = switch shape {
        case "producer-equivalent", "producer-wrong-shape": [classFile, extensionFile]
        case "producer-owner-only": [classFile]
        case "producer-extension-only": [extensionFile]
        default: []
        }
        let bundledIndex = BundledDeclarationIndex(keys: [
            BundledMemberKey(ownerFQName: pairFQName, name: copyName, arity: memberParameters.count),
        ], indexedUserSourceFiles: indexedUserSourceFiles)
        let diagnostics = DiagnosticEngine()
        bundledIndex.warnSyntheticOverlaps(
            symbols: symbols, types: types, diagnostics: diagnostics,
            interner: interner, sourceManager: sourceManager
        )
        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == (["equivalent", "other-owner", "three-binders", "non-generic", "same-bound", "imported-extension", "distinct-extension", "producer-equivalent"].contains(shape) ? 0 : 1))
    }

    @Test(arguments: ["bundled-wrapper", "user-wrapper", "wrong-width", "nominal-collision", "compatibility-stub"])
    func compilerPrimitiveMemberIsDistinctFromOnlyItsBundledPackageWrapper(shape: String) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let sources = SourceManager()
        let file = sources.addFile(path: "Numbers.kt", contents: Data(), origin: shape == "user-wrapper" ? .user : .bundledStdlib)
        let location = SourceLocation(file: file, offset: 0)
        let site = SourceRange(start: location, end: location)
        let packageName = interner.intern("kotlin")
        let intName = interner.intern("Int")
        let invName = interner.intern("inv")
        let ownerName = [packageName, intName]
        let owner = symbols.define(kind: .class, name: intName, fqName: ownerName, declSite: nil, visibility: .public, flags: [.synthetic])
        let member = symbols.define(
            kind: .function, name: invName, fqName: ownerName + [invName], declSite: nil,
            visibility: .public, flags: shape == "compatibility-stub" ? [.synthetic] : [.synthetic, .compilerDefinedMember]
        )
        symbols.setParentSymbol(owner, for: member)
        let signature = FunctionSignature(receiverType: types.intType, parameterTypes: [], returnType: types.intType)
        symbols.setFunctionSignature(signature, for: member)

        let wrapper = symbols.define(kind: .function, name: invName, fqName: [packageName, invName], declSite: site, visibility: .public)
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: types.intType, parameterTypes: [],
            returnType: shape == "wrong-width" ? types.longType : types.intType
        ), for: wrapper)
        if shape == "nominal-collision" {
            let other = symbols.define(kind: .function, name: invName, fqName: ownerName + [invName], declSite: site, visibility: .public)
            symbols.setParentSymbol(owner, for: other)
            symbols.setFunctionSignature(signature, for: other)
        }

        let diagnostics = DiagnosticEngine()
        BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: ownerName, name: invName, arity: 0)])
            .warnSyntheticOverlaps(symbols: symbols, types: types, diagnostics: diagnostics, interner: interner, sourceManager: sources)
        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == (shape == "bundled-wrapper" ? 0 : 1))
    }

    @Test(arguments: ["bundled", "imported", "user", "nonnull-wrapper", "wrong-result", "nominal-collision"])
    func genuineAnyMemberIsDistinctOnlyFromNullableBundledExtension(shape: String) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let sources = SourceManager()
        let file = sources.addFile(path: "Nullable.kt", contents: Data(), origin: shape == "user" ? .user : .bundledStdlib)
        let location = SourceLocation(file: file, offset: 0)
        let site = SourceRange(start: location, end: location)
        let kotlin = interner.intern("kotlin")
        let any = interner.intern("Any")
        let hash = interner.intern("hashCode")
        let ownerName = [kotlin, any]
        let owner = symbols.define(kind: .class, name: any, fqName: ownerName, declSite: nil, visibility: .public)
        types.anyClassSymbol = owner
        let member = symbols.define(
            kind: .function, name: hash, fqName: ownerName + [hash], declSite: nil,
            visibility: .public, flags: [.synthetic, .openType]
        )
        symbols.setParentSymbol(owner, for: member)
        let signature = FunctionSignature(receiverType: types.anyType, parameterTypes: [], returnType: types.intType)
        symbols.setFunctionSignature(signature, for: member)
        let extensionSymbol = symbols.define(
            kind: .function, name: hash, fqName: [kotlin, hash],
            declSite: shape == "imported" ? nil : site, visibility: .public
        )
        if shape == "imported" { symbols.markImportedStdlibSymbol(extensionSymbol) }
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: shape == "nonnull-wrapper" ? types.anyType : types.nullableAnyType,
            parameterTypes: [], returnType: shape == "wrong-result" ? types.longType : types.intType
        ), for: extensionSymbol)
        if shape == "nominal-collision" {
            let duplicate = symbols.define(
                kind: .function, name: hash, fqName: ownerName + [hash], declSite: site, visibility: .public
            )
            symbols.setParentSymbol(owner, for: duplicate)
            symbols.setFunctionSignature(signature, for: duplicate)
        }
        let diagnostics = DiagnosticEngine()
        BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: ownerName, name: hash, arity: 0)])
            .warnSyntheticOverlaps(symbols: symbols, types: types, diagnostics: diagnostics, interner: interner, sourceManager: sources)
        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == (["bundled", "imported"].contains(shape) ? 0 : 1))
    }

    @Test(arguments: ["bundled", "imported", "user", "same-parameter", "mixed-collision", "nominal-collision"])
    func compilerPrimitiveMemberAllowsDistinctOverloadInBundledSubpackage(shape: String) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let sources = SourceManager()
        let file = sources.addFile(path: "Char.kt", contents: Data(), origin: shape == "user" ? .user : .bundledStdlib)
        let location = SourceLocation(file: file, offset: 0)
        let site = SourceRange(start: location, end: location)
        let kotlin = interner.intern("kotlin")
        let text = interner.intern("text")
        let char = interner.intern("Char")
        let plus = interner.intern("plus")
        let ownerName = [kotlin, char]
        _ = symbols.define(kind: .package, name: text, fqName: [kotlin, text], declSite: nil, visibility: .public)
        let owner = symbols.define(kind: .class, name: char, fqName: ownerName, declSite: nil, visibility: .public)
        let member = symbols.define(
            kind: .function, name: plus, fqName: ownerName + [plus], declSite: nil,
            visibility: .public, flags: [.synthetic, .compilerDefinedMember]
        )
        symbols.setParentSymbol(owner, for: member)
        let signature = FunctionSignature(receiverType: types.charType, parameterTypes: [types.intType], returnType: types.charType)
        symbols.setFunctionSignature(signature, for: member)

        let declared = symbols.define(
            kind: .function, name: plus, fqName: [kotlin, text, plus],
            declSite: shape == "imported" ? nil : site, visibility: .public
        )
        if shape == "imported" {
            symbols.markImportedStdlibSymbol(declared)
        }
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: types.charType,
            parameterTypes: [shape == "same-parameter" ? types.intType : types.stringType],
            returnType: types.stringType
        ), for: declared)
        if shape == "mixed-collision" {
            let duplicate = symbols.define(
                kind: .function, name: plus, fqName: [kotlin, text, plus], declSite: site, visibility: .public
            )
            symbols.setFunctionSignature(FunctionSignature(
                receiverType: types.charType, parameterTypes: [types.intType], returnType: types.stringType
            ), for: duplicate)
        }
        if shape == "nominal-collision" {
            let duplicate = symbols.define(kind: .function, name: plus, fqName: ownerName + [plus], declSite: site, visibility: .public)
            symbols.setParentSymbol(owner, for: duplicate)
            symbols.setFunctionSignature(signature, for: duplicate)
        }

        let diagnostics = DiagnosticEngine()
        BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: ownerName, name: plus, arity: 1)])
            .warnSyntheticOverlaps(symbols: symbols, types: types, diagnostics: diagnostics, interner: interner, sourceManager: sources)
        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == (["bundled", "imported"].contains(shape) ? 0 : 1))
    }

    @Test
    func syntheticPairCopyWithoutBundledExtensionStillWarns() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let pairFQName = intern(["kotlin", "Pair"], interner)
        let pairSymbol = symbols.define(
            kind: .class,
            name: interner.intern("Pair"),
            fqName: pairFQName,
            declSite: nil,
            visibility: .public
        )
        let pairType = types.make(.classType(ClassType(classSymbol: pairSymbol)))
        let copyName = interner.intern("copy")
        let syntheticMember = symbols.define(
            kind: .function,
            name: copyName,
            fqName: pairFQName + [copyName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(pairSymbol, for: syntheticMember)
        symbols.setFunctionSignature(
            FunctionSignature(
                parameterTypes: [types.anyType, types.anyType],
                returnType: pairType
            ),
            for: syntheticMember
        )

        let bundledIndex = BundledDeclarationIndex(keys: [
            BundledMemberKey(ownerFQName: pairFQName, name: copyName, arity: 2),
        ])
        let diagnostics = DiagnosticEngine()
        bundledIndex.warnSyntheticOverlaps(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: interner
        )

        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == 1)
    }

    @Test
    func syntheticAliasWithDifferentOwnerEmitsWarning() throws {
        try checkSyntheticAlias(
            mutateSource: { symbols, _, interner, range, sourceSymbol in
                let otherOwner = symbols.define(
                    kind: .interface, name: interner.intern("Other"),
                    fqName: intern(["sample", "Other"], interner), declSite: range, visibility: .public
                )
                symbols.setParentSymbol(otherOwner, for: sourceSymbol)
            },
            expectedWarningCount: 1
        )
    }

    @Test
    func syntheticAliasWithDifferentSignatureEmitsWarning() throws {
        try checkSyntheticAlias(
            mutateSource: { symbols, types, _, _, sourceSymbol in
                let ownerSymbol = symbols.parentSymbol(for: sourceSymbol)!
                let receiverType = types.make(.classType(ClassType(classSymbol: ownerSymbol)))
                symbols.setFunctionSignature(
                    FunctionSignature(receiverType: receiverType, parameterTypes: [], returnType: types.intType),
                    for: sourceSymbol
                )
            },
            expectedWarningCount: 1
        )
    }

    @Test
    func syntheticAliasWithDifferentExternalLinkNameEmitsWarning() throws {
        try checkSyntheticAlias(
            mutateSource: { symbols, _, _, _, sourceSymbol in
                symbols.setExternalLinkName("different_link_name", for: sourceSymbol)
            },
            expectedWarningCount: 1
        )
    }

    @Test
    func syntheticAliasWithDifferentMemberNameEmitsWarning() throws {
        try checkSyntheticAlias(
            sourceMemberName: "otherMember",
            expectedWarningCount: 1
        )
    }

    private func checkSyntheticAlias(
        sourceMemberName: String = "toHashSet",
        mutateSource: ((SymbolTable, TypeSystem, StringInterner, SourceRange, SymbolID) -> Void)? = nil,
        expectedWarningCount: Int
    ) throws {
        let sourceManager = SourceManager()
        let fileID = sourceManager.addFile(
            path: "__bundled_sequence_source.kt",
            contents: Data("".utf8),
            origin: .bundledStdlib
        )
        let range = SourceRange(
            start: SourceLocation(file: fileID, offset: 0),
            end: SourceLocation(file: fileID, offset: 0)
        )
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let ownerFQName = intern(["kotlin", "sequences", "Sequence"], interner)
        let ownerName = interner.intern("Sequence")
        let ownerSymbol = symbols.define(
            kind: .interface,
            name: ownerName,
            fqName: ownerFQName,
            declSite: range,
            visibility: .public
        )
        let receiverType = types.make(.classType(ClassType(classSymbol: ownerSymbol)))
        let memberName = interner.intern("toHashSet")
        let signature = FunctionSignature(
            receiverType: receiverType,
            parameterTypes: [],
            returnType: types.anyType
        )
        let sourceName = interner.intern(sourceMemberName)
        let sourceSymbol = symbols.define(
            kind: .function,
            name: sourceName,
            fqName: intern(["kotlin", "sequences"], interner) + [sourceName],
            declSite: range,
            visibility: .public
        )
        symbols.setParentSymbol(ownerSymbol, for: sourceSymbol)
        symbols.setFunctionSignature(signature, for: sourceSymbol)
        symbols.setExternalLinkName(runtimeABIName(.sequenceToHashSet), for: sourceSymbol)

        mutateSource?(symbols, types, interner, range, sourceSymbol)

        let aliasSymbol = symbols.define(
            kind: .function,
            name: memberName,
            fqName: ownerFQName + [memberName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(ownerSymbol, for: aliasSymbol)
        symbols.setFunctionSignature(signature, for: aliasSymbol)
        symbols.setExternalLinkName(runtimeABIName(.sequenceToHashSet), for: aliasSymbol)

        var bundledIndex = BundledDeclarationIndex.empty
        bundledIndex.insert(
            BundledMemberKey(ownerFQName: ownerFQName, name: memberName, arity: 0)
        )
        let diagnostics = DiagnosticEngine()
        bundledIndex.warnSyntheticOverlaps(
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: interner
        )

        let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0102" }
        #expect(warnings.count == expectedWarningCount)
    }

    @Test
    func comparisonsCompareByUsesBundledDeclarationsWithoutSyntheticOverlaps() throws {
        let ctx = try semaContext(from: """
            import kotlin.comparisons.compareBy

            data class Row(val first: Int, val second: Int, val third: Int)
            val one: Comparator<Row> = compareBy { it.first }
            val two: Comparator<Row> = compareBy({ it.first }, { it.second })
            val three: Comparator<Row> = compareBy({ it.first }, { it.second }, { it.third })
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("compareBy")
        })
        let sema = try #require(ctx.sema)
        let owner = intern(["kotlin", "comparisons"], ctx.interner)
        let name = ctx.interner.intern("compareBy")
        for arity in [1, 2, 3] {
            let declarations = matchingFunctions(owner: owner, name: name, arity: arity, sema: sema)
            #expect(declarations.contains {
                sema.symbols.isSourceBackedSymbol($0)
                    && sema.symbols.symbol($0)?.flags.contains(.synthetic) == false
            })
            #expect(!declarations.contains {
                sema.symbols.symbol($0)?.flags.contains(.synthetic) == true
                    && sema.symbols.symbol($0)?.flags.contains(.importedLibrary) == false
            })
        }
    }

    @Test
    func astBuildResolvesDefaultImportedReceiverTypes() throws {
        let (ast, ctx) = try buildBundledAST(sources: [
            "package kotlin.collections\n\ninterface List<T>",
            """
            package kotlin.text

            fun <T> List<T>.joinToString(
                separator: String = ", ",
                prefix: String = "",
                postfix: String = ""
            ): String = TODO()
            """
        ])

        let index = BundledDeclarationIndex.build(
            ast: ast,
            sourceManager: ctx.sourceManager,
            interner: ctx.interner
        )

        let listOwner = intern(["kotlin", "collections", "List"], ctx.interner)
        let iterableOwner = intern(["kotlin", "collections", "Iterable"], ctx.interner)
        let joinToString = ctx.interner.intern("joinToString")

        #expect(index.contains(owner: listOwner, name: joinToString, arity: 3))
        #expect(!index.contains(owner: iterableOwner, name: joinToString, arity: 3))
    }

    private func buildBundledAST(_ source: String) throws -> (ASTModule, CompilationContext) {
        let path = "__bundled_test.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: .bundledStdlib)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        return (try #require(ctx.ast), ctx)
    }

    private func buildBundledAST(sources: [String]) throws -> (ASTModule, CompilationContext) {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: true)
        for (index, source) in sources.enumerated() {
            let path = "__bundled_test_\(index).kt"
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: .bundledStdlib)
        }
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        return (try #require(ctx.ast), ctx)
    }

    private func intern(_ parts: [String], _ interner: StringInterner) -> [InternedString] {
        parts.map { interner.intern($0) }
    }

    private func matchingFunctions(
        owner: [InternedString],
        name: InternedString,
        arity: Int,
        sema: SemaModule
    ) -> [SymbolID] {
        sema.symbols.lookupAll(fqName: owner + [name]).filter { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: symbolID)
            else {
                return false
            }
            return signature.parameterTypes.count == arity
        }
    }

    private func matchingExtensionFunctions(
        packageFQName: [InternedString],
        receiverOwner: [InternedString],
        name: InternedString,
        arity: Int,
        sema: SemaModule
    ) -> [SymbolID] {
        sema.symbols.lookupAll(fqName: packageFQName + [name]).filter { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: symbolID),
                  signature.parameterTypes.count == arity,
                  let receiverType = signature.receiverType,
                  let actualOwner = nominalOwnerFQName(for: receiverType, sema: sema)
            else {
                return false
            }
            return actualOwner == receiverOwner
        }
    }

    private func nominalOwnerFQName(for typeID: TypeID, sema: SemaModule) -> [InternedString]? {
        switch sema.types.kind(of: sema.types.makeNonNullable(typeID)) {
        case let .classType(classType):
            sema.symbols.symbol(classType.classSymbol)?.fqName
        default:
            nil
        }
    }

    private func sourcePath(
        for symbolID: SymbolID,
        sema: SemaModule,
        ctx: CompilationContext
    ) -> String? {
        let fileID = sema.symbols.sourceFileID(for: symbolID)
            ?? sema.symbols.symbol(symbolID)?.declSite?.start.file
        guard let fileID else {
            return nil
        }
        return ctx.sourceManager.path(of: fileID)
    }
}
