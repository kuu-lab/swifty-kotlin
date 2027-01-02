@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CoroutineExceptionHandlerSourceOwnershipTests {
    @Test(arguments: [0, 1, 2, 3])
    func importedContextElementPreservesDeclaredParents(edgeMode: Int) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: .empty, projectsCoroutineContextIsActive: false
        )
        phase.registerCoroutinePackageTree(context: &context)
        phase.registerChannelAndFlowPackages(context: &context)
        phase.registerCoreCoroutineTypes(context: &context)
        phase.registerCoroutineNominalTypes(context: &context)
        let owner = try #require(context.kotlinCoroutineContextSymbol)
        let path = context.kotlinCoroutinesPkg + ["CoroutineContext", "Element"].map(interner.intern)
        let element = symbols.define(
            kind: .interface, name: interner.intern("Element"), fqName: path,
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        symbols.setParentSymbol(owner, for: element)
        let markerName = interner.intern("OtherParent")
        let markerPath = context.kotlinCoroutinesPkg + [markerName]
        let marker = symbols.define(
            kind: .interface, name: markerName, fqName: markerPath,
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let markerBinder = symbols.define(
            kind: .typeParameter, name: interner.intern("T"),
            fqName: markerPath + [interner.intern("T")], declSite: nil,
            visibility: .private, flags: [.importedLibrary]
        )
        types.setNominalTypeParameterSymbols([markerBinder], for: marker)
        types.setNominalTypeParameterVariances([.out], for: marker)
        let markerArgs: [TypeArg] = [.invariant(types.stringType)]
        symbols.setDirectSupertypes(edgeMode == 1 || edgeMode == 3 ? [marker, owner] : [marker], for: element)
        types.setNominalDirectSupertypes(edgeMode == 2 || edgeMode == 3 ? [marker, owner] : [marker], for: element)
        symbols.setSupertypeTypeArgs(markerArgs, for: element, supertype: marker)
        types.setNominalSupertypeTypeArgs(markerArgs, for: element, supertype: marker)
        for _ in 0 ..< 2 {
            phase.registerCoroutineContextHierarchy(context: &context)
            #expect(context.coroutineContextElementSymbol == element)
            #expect(symbols.parentSymbol(for: element) == owner)
            #expect(symbols.directSupertypes(for: element) == [marker, owner])
            #expect(Set(types.directNominalSupertypes(for: element)) == Set([marker, owner]))
            #expect(symbols.directSubtypes(of: marker).contains(element))
            #expect(symbols.supertypeTypeArgs(for: element, supertype: marker) == markerArgs)
            #expect(types.nominalSupertypeTypeArgs(for: element, supertype: marker) == markerArgs)
            let job = try #require(context.jobSymbol)
            #expect(symbols.directSupertypes(for: job).contains(element))
            #expect(types.directNominalSupertypes(for: job).contains(element))
        }
    }

    @Test(arguments: [0, 1, 2, 3, 4])
    func importedExceptionHandlerPreservesDeclaredParents(edgeMode: Int) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: .empty, projectsCoroutineContextIsActive: false
        )
        phase.registerCoroutinePackageTree(context: &context)
        phase.registerChannelAndFlowPackages(context: &context)
        phase.registerCoreCoroutineTypes(context: &context)
        phase.registerCoroutineNominalTypes(context: &context)
        phase.registerCoroutineContextHierarchy(context: &context)
        let owner = try #require(context.coroutineContextSymbol)
        let element = try #require(context.coroutineContextElementSymbol)
        let handlerPath = context.coroutinesPkg + [interner.intern("CoroutineExceptionHandler")]
        let handler = symbols.define(
            kind: .interface, name: handlerPath.last!, fqName: handlerPath,
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let markerName = interner.intern("OtherHandlerParent")
        let markerPath = context.coroutinesPkg + [markerName]
        let marker = symbols.define(
            kind: .interface, name: markerName, fqName: markerPath,
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let markerBinder = symbols.define(
            kind: .typeParameter, name: interner.intern("T"),
            fqName: markerPath + [interner.intern("T")], declSite: nil,
            visibility: .private, flags: [.importedLibrary]
        )
        types.setNominalTypeParameterSymbols([markerBinder], for: marker)
        types.setNominalTypeParameterVariances([.out], for: marker)
        let markerArgs: [TypeArg] = [.invariant(types.stringType)]
        let symbolParents = edgeMode == 4 ? [marker] : edgeMode == 1 || edgeMode == 3 ? [marker, element, owner] : [marker, element]
        let typeParents = edgeMode == 4 ? [marker] : edgeMode == 2 || edgeMode == 3 ? [marker, owner, element] : [marker, owner]
        symbols.setDirectSupertypes(symbolParents, for: handler)
        types.setNominalDirectSupertypes(typeParents, for: handler)
        symbols.setSupertypeTypeArgs(markerArgs, for: handler, supertype: marker)
        types.setNominalSupertypeTypeArgs(markerArgs, for: handler, supertype: marker)
        for _ in 0 ..< 2 {
            phase.registerCoroutineContextElements(context: &context, isWasmTarget: false)
            #expect(context.coroutineExceptionHandlerSymbol == handler)
            #expect(symbols.directSupertypes(for: handler) == [marker, element, owner])
            #expect(Set(types.directNominalSupertypes(for: handler)) == Set([marker, element, owner]))
            #expect(symbols.directSubtypes(of: marker).contains(handler))
            #expect(symbols.supertypeTypeArgs(for: handler, supertype: marker) == markerArgs)
            #expect(types.nominalSupertypeTypeArgs(for: handler, supertype: marker) == markerArgs)
            let key = try #require(symbols.companionObjectSymbol(for: handler))
            #expect(symbols.parentSymbol(for: key) == handler)
        }
    }

    @Test
    func bootstrapContextAndContinuationNominalTypesRetainTheirShapes() throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        for hasSourceEmpty in [false, true] {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            types.symbolTable = symbols
            let emptyPath = ["kotlin", "coroutines", "EmptyCoroutineContext"].map(interner.intern)
            let index = hasSourceEmpty ? BundledDeclarationIndex(keys: [
                BundledMemberKey(ownerFQName: emptyPath, name: interner.intern("fold"), arity: 2),
            ]) : .empty
            BundledSyntheticStubRegistration.bundledIndex = index
            BundledSyntheticStubRegistration.types = types
            BundledSyntheticStubRegistration.skippedCount = 0
            var context = SyntheticCoroutineRegistryContext(
                symbols: symbols, types: types, interner: interner,
                bundledIndex: index, projectsCoroutineContextIsActive: false
            )
            phase.registerCoroutinePackageTree(context: &context)
            phase.registerChannelAndFlowPackages(context: &context)
            phase.registerCoreCoroutineTypes(context: &context)
            phase.registerCoroutineNominalTypes(context: &context)
            var previousTypesInOrder: [TypeID] = []
            for _ in 0 ..< 2 {
                phase.registerContinuationStubs(context: &context)
                phase.registerCoroutineContextHierarchy(context: &context)
                phase.registerCoroutineContextElements(context: &context, isWasmTarget: false)
                phase.registerEmptyCoroutineContextStub(context: &context)
                let rootCancellation = try #require(context.rootCancellationSymbol)
                let coroutineContext = try #require(context.coroutineContextSymbol)
                let element = try #require(context.coroutineContextElementSymbol)
                let handler = try #require(context.coroutineExceptionHandlerSymbol)
                let key = try #require(symbols.companionObjectSymbol(for: handler))
                #expect(symbols.parentSymbol(for: key) == handler)
                #expect(symbols.directSupertypes(for: handler) == [element, coroutineContext])
                var ids = [rootCancellation, coroutineContext, element, handler, key]
                if hasSourceEmpty {
                    #expect(symbols.lookupAll(fqName: emptyPath).isEmpty)
                } else {
                    let empty = try #require(symbols.lookup(fqName: emptyPath))
                    #expect(symbols.directSupertypes(for: empty) == [coroutineContext])
                    ids.append(empty)
                }
                var actualTypes: [TypeID] = []
                for id in ids {
                    let type = try #require(symbols.propertyType(for: id))
                    #expect(type == types.make(.classType(ClassType(
                        classSymbol: id, args: [], nullability: .nonNull
                    ))))
                    actualTypes.append(type)
                }
                #expect(Set(actualTypes).count == (hasSourceEmpty ? 5 : 6))
                #expect(context.rootCancellationType == actualTypes[0])
                #expect(context.coroutineContextType == actualTypes[1])
                #expect(context.coroutineExceptionHandlerType == actualTypes[3])
                if !previousTypesInOrder.isEmpty {
                    #expect(actualTypes == previousTypesInOrder)
                }
                previousTypesInOrder = actualTypes
            }
        }
    }

    @Test func noStdlibDoesNotInventInternalExceptionHandler() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "handleCoroutineException"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceHandlerPreservesNamedArgumentsAndRuntimeABI() throws {
        let ctx = makeContextFromSource("""
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.InternalCoroutinesApi
        import kotlinx.coroutines.handleCoroutineException

        @OptIn(InternalCoroutinesApi::class)
        fun report(ctx: CoroutineContext, error: Throwable) {
            handleCoroutineException(context = ctx, exception = error)
        }
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["__bundled_kotlinx/coroutines/Annotations.kt",
                     "__bundled_kotlin/internal/Annotations.kt",
                     "__bundled_kotlinx/coroutines/CoroutineExceptionHandlerApi.kt"] {
            let source = try #require(sources.first { $0.path == path })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "handleCoroutineException"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let symbol = try #require(declarations.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
        let file = try #require(sema.symbols.sourceFileID(for: symbol))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == ["context", "exception"])
        #expect(signature.returnType == sema.types.unitType)
        #expect(sema.symbols.externalLinkName(for: symbol) == "kk_handle_coroutine_exception")
    }
}

@Suite
struct CoroutineExceptionHandlerFactorySourceTests {
    @Test(arguments: StdlibProfile.allCases)
    func combinedCallbackFactoryUsesOneRuntimeArgument(profile: StdlibProfile) throws {
        let source = """
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.CoroutineExceptionHandler

        private var captures: Int = 0

        fun noncapturing(): CoroutineExceptionHandler =
            CoroutineExceptionHandler { _, _ -> }

        fun capturing(expected: Throwable): CoroutineExceptionHandler =
            CoroutineExceptionHandler(handler = { _, actual ->
                if (actual === expected) captures += 1
            })

        fun forwarding(handler: (CoroutineContext, Throwable) -> Unit): CoroutineExceptionHandler =
            CoroutineExceptionHandler(handler)
        """
        let catalog = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let library = catalog.first {
            $0.path == "__bundled_native/CoroutineExceptionHandlerFactory.kt"
        }
        #expect((library != nil) == (profile == .full))
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path.hasSuffix("/CoroutineExceptionHandlerFactory.kt")
        })
        var routes: [(TargetTriple, Bool)] = [(.hostDefault(), false), (.wasmWASI, false)]
        if library != nil { routes.append((.hostDefault(), true)) }
        for (target, bundled) in routes {
            let path = "exception-handler-factory-user.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: path, contents: Data(source.utf8))
            if bundled, let library {
                _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "ExceptionHandlerFactoryTests", inputs: [path], outputPath: "unused.kir",
                    emit: .kirDump, target: target, includeStdlib: false,
                    allowDefaultStdlibLibrary: false, stdlibProfile: profile
                ),
                sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            if profile == .minimal {
                try runSema(ctx)
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.filter { $0.code == "KSWIFTK-LIB-0036" }.count == 1)
                #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0023" }.count == 3)
                #expect(errors.count == 4)
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let fqName = ["kotlinx", "coroutines", "CoroutineExceptionHandler"].map(ctx.interner.intern)
            let nominals = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .interface }
            let factories = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .function }
            #expect(nominals.count == 1)
            #expect(factories.count == 1)
            let nominal = try #require(nominals.first)
            let factory = try #require(factories.first)
            #expect(sema.symbols.isSourceBackedSymbol(factory) == bundled)
            #expect(sema.symbols.externalLinkName(for: factory) == "kk_exception_handler_create")
            let signature = try #require(sema.symbols.functionSignature(for: factory))
            #expect(signature.returnType == sema.symbols.propertyType(for: nominal))
            #expect(signature.parameterTypes.count == 1)
            let callback = try #require(signature.parameterTypes.first)
            guard case let .functionType(callbackType) = sema.types.kind(of: callback) else {
                Issue.record("Expected the actual typed two-argument callback")
                continue
            }
            #expect(callbackType.params.count == 2)
            #expect(callbackType.returnType == sema.types.unitType)
            var count = 0
            var capturedBoxPassed = false
            for decl in kir.arena.declarations {
                guard case let .function(function) = decl else { continue }
                var combinedValues: Set<KIRExprID> = []
                for instruction in function.body {
                    if case let .call(_, callee, _, result?, _, _, _, _) = instruction,
                       ctx.interner.resolve(callee) == "kk_function_create_2"
                    {
                        combinedValues.insert(result)
                    }
                    if case let .copy(from, to) = instruction, combinedValues.contains(from) {
                        combinedValues.insert(to)
                    }
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == "kk_exception_handler_create"
                    else { continue }
                    #expect(symbol == factory)
                    #expect(arguments.count == 1)
                    #expect(!canThrow)
                    if let argument = arguments.first, combinedValues.contains(argument) {
                        capturedBoxPassed = true
                    }
                    count += 1
                }
            }
            #expect(count == 3)
            #expect(capturedBoxPassed, "The capturing callback must cross the one-word bridge as its combined callable value")
        }
    }
}
