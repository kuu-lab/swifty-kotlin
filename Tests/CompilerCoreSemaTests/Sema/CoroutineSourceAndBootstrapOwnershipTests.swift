@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ContinuationFactorySourceTests {
    @Test(arguments: StdlibProfile.allCases)
    func constructorLikeFactoryPreservesTheRuntimeCallAcrossSourceAndBootstrap(profile: StdlibProfile) throws {
        let source = """
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.CoroutineContext

        fun throughNamedArguments(context: CoroutineContext): Continuation<String?> =
            Continuation<String?>(resumeWith = { _: Result<String?> -> }, context = context)

        fun throughTrailingLambda(context: CoroutineContext): Continuation<Int> =
            Continuation(context) { _: Result<Int> -> }
        """
        let library = try #require(BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == "__bundled_native/ContinuationFactory.kt"
        })
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path.hasSuffix("/ContinuationFactory.kt")
        })
        let routes: [(target: TargetTriple, sourceBacked: Bool)] = [
            (.hostDefault(), false),
            (.hostDefault(), true),
            (.wasmWASI, false),
        ]
        for route in routes {
            let ctx = makeContext(source, target: route.target, profile: profile, library: route.sourceBacked ? library : nil)
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let fqName = ["kotlin", "coroutines", "Continuation"].map(ctx.interner.intern)
            #expect(sema.bundledIndex.contains(owner: Array(fqName.dropLast()), name: fqName[2], arity: 2) == route.sourceBacked)
            let factories = sema.symbols.lookupAll(fqName: fqName).filter {
                sema.symbols.symbol($0)?.kind == .function
            }
            try #require(factories.count == 1)
            let factory = try #require(factories.first)
            let site = sema.symbols.symbol(factory)?.declSite
            #expect((site.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .bundledStdlib) == route.sourceBacked)
            let signature = try #require(sema.symbols.functionSignature(for: factory))
            #expect(!signature.isSuspend)
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(signature.parameterTypes.count == 2)
            let parameterNames = signature.valueParameterSymbols.compactMap {
                sema.symbols.symbol($0)?.name
            }.map(ctx.interner.resolve)
            #expect(parameterNames == ["context", "resumeWith"])

            var callCount = 0
            for declaration in kir.arena.declarations {
                guard case let .function(function) = declaration else { continue }
                for instruction in function.body {
                    guard case let .call(symbol, name, arguments, _, canThrow, _, _, _) = instruction,
                          ctx.interner.resolve(name) == "kk_coroutine_continuation_factory"
                    else { continue }
                    #expect(symbol == factory)
                    #expect(arguments.count == 2)
                    #expect(!canThrow)
                    callCount += 1
                }
            }
            #expect(callCount == 2)
        }
    }

    private func makeContext(
        _ source: String,
        target: TargetTriple,
        profile: StdlibProfile,
        library: (path: String, contents: Data)?
    ) -> CompilationContext {
        let path = "continuation-factory-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        if let library {
            _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(
                moduleName: "ContinuationFactorySourceTests",
                inputs: [path],
                outputPath: "unused.kir",
                emit: .kirDump,
                target: target,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false,
                stdlibProfile: profile
            ),
            sourceManager: manager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
    }
}

@Suite
struct CoroutineSuspendedBootstrapOwnershipTests {
    @Test(arguments: [false, true])
    func suspendedMarkerHasSingleBootstrapOnlyWithoutDeclaration(hasDeclaration: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let fqName = ["kotlin", "coroutines", "intrinsics", "COROUTINE_SUSPENDED"].map(interner.intern)
        let owner = Array(fqName.dropLast())
        let bundledIndex = hasDeclaration
            ? BundledDeclarationIndex(keys: [BundledMemberKey(ownerFQName: owner, name: fqName[3], arity: 0)])
            : .empty

        phase.registerSyntheticDelegateStubs(
            symbols: symbols, types: types, interner: interner, bundledIndex: bundledIndex
        )
        let first = symbols.lookupAll(fqName: fqName)
        if hasDeclaration {
            #expect(first.isEmpty)
        } else {
            try #require(first.count == 1)
            let marker = first[0]
            #expect(symbols.symbol(marker)?.kind == .property)
            #expect(symbols.symbol(marker)?.flags.contains(.synthetic) == true)
            #expect(symbols.parentSymbol(for: marker) == symbols.lookup(fqName: owner))
            #expect(symbols.propertyType(for: marker) == types.anyType)
            #expect(symbols.externalLinkName(for: marker) == "kk_coroutine_suspended")
        }

        // Re-entering the complete delegate registry must preserve the
        // marker's identity (or the source-owned absence) and linkage.
        phase.registerSyntheticDelegateStubs(
            symbols: symbols, types: types, interner: interner, bundledIndex: bundledIndex
        )
        #expect(symbols.lookupAll(fqName: fqName) == first)
        if let marker = first.first {
            #expect(symbols.propertyType(for: marker) == types.anyType)
            #expect(symbols.externalLinkName(for: marker) == "kk_coroutine_suspended")
        }
    }

    @Test(arguments: [TargetTriple.hostDefault(), .wasmWASI])
    func actualBootstrapMarkerReadKeepsTheExistingABI(target: TargetTriple) throws {
        let source = """
        import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
        fun sentinel(): Any = COROUTINE_SUSPENDED
        """
        let user = "coroutine-suspended-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: user, contents: Data(source.utf8))
        let ctx = CompilationContext(
            options: CompilerOptions(
                moduleName: "CoroutineSuspendedTests", inputs: [user], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false, allowDefaultStdlibLibrary: false
            ),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "intrinsics", "COROUTINE_SUSPENDED"].map(ctx.interner.intern)
        let rows = sema.symbols.lookupAll(fqName: fqName)
        try #require(rows.count == 1)
        let marker = rows[0]
        #expect(sema.symbols.propertyType(for: marker) == sema.types.anyType)
        let link = try #require(sema.symbols.externalLinkName(for: marker))
        let kir = try #require(ctx.kir)
        let function = try #require(kir.arena.declarations.compactMap(\.function).first {
            ctx.interner.resolve($0.name) == "sentinel"
        })
        let calls = function.body.filter {
            if case let .call(_, callee, args, _, canThrow, _, _, _) = $0 {
                return ctx.interner.resolve(callee) == link && args.isEmpty && !canThrow
            }
            return false
        }
        #expect(calls.count == 1)
    }
}

@Suite
struct CoroutineContextKeyOwnershipTests {
    private static let routes: [(target: TargetTriple, bundled: Bool)] = [
        (.hostDefault(), false), (.hostDefault(), true),
        (.wasmWASI, false), (.wasmWASI, true),
    ]

    @Test(arguments: StdlibProfile.allCases)
    func nestedKeyKeepsItsElementBoundInBundledAndBootstrapContexts(profile: StdlibProfile) throws {
        let input = """
        import kotlin.coroutines.CoroutineContext

        object UserKey : CoroutineContext.Key<UserElement>
        class UserElement : CoroutineContext.Element {
            override val key: CoroutineContext.Key<*> = UserKey
        }

        """
        let contextMembers = """
        fun find(context: CoroutineContext): UserElement? = context[UserKey]
        fun findExplicit(context: CoroutineContext): UserElement? = context.get(UserKey)
        fun remove(context: CoroutineContext): CoroutineContext = context.minusKey(UserKey)
        """
        for route in Self.routes {
            let ctx = try makeContext(
                route.bundled ? input + "\n" + contextMembers : input, profile: profile,
                target: route.target, bundled: route.bundled
            )
            let manager = ctx.sourceManager
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ownerName = ["kotlin", "coroutines", "CoroutineContext"].map(ctx.interner.intern)
            let keyName = ownerName + [ctx.interner.intern("Key")]
            let owner = try #require(sema.symbols.lookup(fqName: ownerName))
            let element = try #require(sema.symbols.lookup(fqName: ownerName + [ctx.interner.intern("Element")]))
            let keys = sema.symbols.lookupAll(fqName: keyName)
            try #require(keys.count == 1)
            let key = try #require(keys.first)
            #expect(sema.symbols.symbol(key)?.kind == .interface)
            #expect(sema.symbols.parentSymbol(for: key) == owner)
            let sourceFile = sema.symbols.sourceFileID(for: key)
            #expect((sourceFile.flatMap { manager.origin(of: $0) } == .bundledStdlib) == route.bundled)
            #expect(sema.bundledIndex.containsNominal(fqName: keyName) == route.bundled)
            #expect(sema.types.nominalTypeParameterVariances(for: key) == [.invariant])
            let parameters = sema.types.nominalTypeParameterSymbols(for: key)
            try #require(parameters.count == 1)
            let parameter = try #require(parameters.first)
            let bounds = sema.symbols.typeParameterUpperBounds(for: parameter)
            try #require(bounds.count == 1)
            let bound = try #require(bounds.first)
            guard case let .classType(elementBound) = sema.types.kind(of: bound) else {
                Issue.record("The key parameter must be bounded by CoroutineContext.Element")
                continue
            }
            #expect(elementBound.classSymbol == element)
            let syntheticParameter = keyName + ["$synthetic", "E"].map(ctx.interner.intern)
            #expect((sema.symbols.lookup(fqName: syntheticParameter) == nil) == route.bundled)
        }
    }
    @Test(arguments: StdlibProfile.allCases)
    func unrelatedKeyAndShadowedElementDoNotMatchTheContextKey(profile: StdlibProfile) throws {
        let source = """
        import kotlin.coroutines.CoroutineContext
        class Shadowed {
            interface Key<E>
            class Element
            val local: Key<Element>? = null
            fun wrongClassifier(key: Key<Element>): CoroutineContext.Key<*> = key
            fun wrongBound(key: CoroutineContext.Key<Element>) { constrained(key) }
        }
        fun <E : CoroutineContext.Element> constrained(key: CoroutineContext.Key<E>) {}
        """
        for route in Self.routes {
            let ctx = try makeContext(
                source, profile: profile, target: route.target, bundled: route.bundled,
                includeUnrelatedBundledKey: true
            )
            try runSema(ctx)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(Set(errors.map(\.code)) == ["KSWIFTK-SEMA-0469", "KSWIFTK-SEMA-BOUND"])
            #expect(errors.allSatisfy { error in
                error.primaryRange.flatMap { ctx.sourceManager.origin(of: $0.start.file) } == .user
            })
            let sema = try #require(ctx.sema)
            let unrelated = ["Shadowed", "Key"].map(ctx.interner.intern)
            #expect(sema.symbols.lookup(fqName: unrelated) != nil)
            #expect(!sema.bundledIndex.containsNominal(fqName: unrelated))
            let otherLibraryKey = ["externalkeys", "OtherContext", "Key"].map(ctx.interner.intern)
            #expect(sema.bundledIndex.containsNominal(fqName: otherLibraryKey))
        }
    }

    private func makeContext(
        _ input: String, profile: StdlibProfile, target: TargetTriple, bundled: Bool,
        includeUnrelatedBundledKey: Bool = false
    ) throws -> CompilationContext {
        let userPath = "coroutine-key-user.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: userPath, contents: Data(input.utf8))
        if includeUnrelatedBundledKey {
            _ = manager.addFile(
                path: "__bundled_externalkeys/OtherContext.kt", contents: Data("""
                package externalkeys
                interface OtherContext {
                    interface Key<E>
                }
                """.utf8), origin: .bundledStdlib
            )
        }
        if bundled {
            let declarations = try BundledStdlib.collectBundledStdlibSources(
                profile: profile, forWasmTarget: target.isWasm
            )
            let library = try #require(declarations.first {
                $0.path == "__bundled_kotlin/coroutines/CoroutineContext.kt"
            })
            _ = manager.addFile(path: library.path, contents: library.contents, origin: .bundledStdlib)
        }
        return CompilationContext(
            options: CompilerOptions(
                moduleName: "CoroutineContextKeyOwnership", inputs: [userPath], outputPath: "unused.kir",
                emit: .kirDump, target: target, includeStdlib: false,
                allowDefaultStdlibLibrary: false, stdlibProfile: profile
            ),
            sourceManager: manager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
    }

}

@Suite
struct CoroutineStartPropertyOwnershipTests {
    @Test
    func propertyUsesOrdinaryBundledDeclaration() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.CoroutineStart
        fun check(start: CoroutineStart): Boolean = start.isLazy
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let source = try #require(sources.first {
            $0.path == "__bundled_kotlinx/coroutines/CoroutineStart.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "CoroutineStart", "isLazy"].map(ctx.interner.intern)
        let properties = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .property }
        #expect(properties.count == 1)
        let property = try #require(properties.first)
        let declaration = try #require(sema.symbols.symbol(property))
        #expect(sema.symbols.propertyType(for: property) == sema.types.booleanType)
        #expect(!declaration.flags.contains(.synthetic))
        #expect(declaration.declSite != nil)
        #expect(sema.symbols.externalLinkName(for: property) == nil)
    }

    @Test
    func noStdlibDoesNotSynthesizeIsLazy() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.CoroutineStart
        fun check(start: CoroutineStart): Boolean = start.isLazy
        """, includeStdlib: false)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "CoroutineStart", "isLazy"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        #expect(ctx.errorDiagnostics.contains { $0.message.contains("isLazy") })
    }
}

@Suite
struct ReceiveChannelAliasSourceOwnershipTests {
    @Test(arguments: ["bare", "source", "imported", "legacyImported"])
    func channelBootstrapDoesNotParentMetadataOnlyTypeParameters(mode: String) throws {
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
        let channelName = interner.intern("Channel")
        let path = context.channelsPkg + [channelName]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let imported = mode == "imported" || mode == "legacyImported"
        let channel = symbols.define(kind: .interface, name: channelName, fqName: path,
            declSite: mode == "source" ? SourceRange(start: location, end: location) : nil,
            visibility: .public, flags: imported ? [.importedLibrary] : [])
        if imported { symbols.markImportedStdlibSymbol(channel) }
        let other = phase.ensureInterfaceSymbol(named: "Other", in: context.channelsPkg, symbols: symbols, interner: interner)
        // T0 from each imported nominal signature is the same producer-local
        // token. The normal decoder uses this reserved negative ID, not a
        // locally defined type-parameter declaration.
        let token = SymbolID(rawValue: DataFlowSemaPhase.syntheticTypeParameterBase)
        symbols.insertFlags(.importedLibrary, for: other)
        symbols.markImportedStdlibSymbol(other)
        types.setNominalTypeParameterSymbols([token], for: other)
        types.setNominalTypeParameterUpperBounds([[types.stringType]], for: other)

        var sourceBinder: SymbolID?
        if mode == "source" {
            let name = interner.intern("Payload")
            let binder = symbols.define(kind: .typeParameter, name: name, fqName: path + [name],
                                        declSite: SourceRange(start: location, end: location), visibility: .private)
            symbols.setParentSymbol(channel, for: binder)
            types.setNominalTypeParameterSymbols([binder], for: channel)
            sourceBinder = binder
        } else if mode == "imported" {
            types.setNominalTypeParameterSymbols([token], for: channel)
            types.setNominalTypeParameterUpperBounds([[types.nullableAnyType]], for: channel)
        }
        var previousBinder: SymbolID?
        for _ in 0 ..< 2 {
            phase.registerCoroutineNominalTypes(context: &context)
            #expect(context.channelSymbol == channel)
            let binder = try #require(types.nominalTypeParameterSymbols(for: channel).first)
            #expect(types.nominalTypeParameterSymbols(for: channel) == [binder])
            if let previousBinder { #expect(binder == previousBinder) }
            previousBinder = binder
            #expect(symbols.symbol(token) == nil)
            #expect(symbols.parentSymbolIfKnown(for: token) == nil)
            #expect(!symbols.children(of: channel).contains(token))
            #expect(types.nominalTypeParameterSymbols(for: other) == [token])
            #expect(types.nominalTypeParameterUpperBounds(for: other) == [[types.stringType]])
            if mode == "imported" {
                #expect(binder == token)
                #expect(types.nominalTypeParameterUpperBounds(for: channel) == [[types.nullableAnyType]])
                #expect(symbols.lookupAll(fqName: path + [interner.intern("E")]).isEmpty)
            } else {
                #expect(symbols.parentSymbol(for: binder) == channel)
                if let sourceBinder {
                    #expect(binder == sourceBinder)
                    #expect(symbols.lookupAll(fqName: path + [interner.intern("E")]).isEmpty)
                } else {
                    #expect(symbols.lookupAll(fqName: path + [interner.intern("E")]) == [binder])
                    #expect(types.nominalTypeParameterVariances(for: channel) == [.invariant])
                }
            }
            let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            #expect(context.channelType == types.make(.classType(ClassType(
                classSymbol: channel, args: [.invariant(element)], nullability: .nonNull
            ))))
        }
    }

    @Test(arguments: [false, true])
    func compatibilityAliasPreservesChannelTypeAndOwnsSourceWhenPresent(authored: Bool) throws {
        let source = """
            import kotlinx.coroutines.channels.Channel
            import kotlinx.coroutines.channels.ReceiveChannel
            fun asChannel(value: ReceiveChannel<String?>): Channel<String?> = value
            fun asAlias(value: Channel<Int>): ReceiveChannel<Int> = value
            suspend fun read(value: ReceiveChannel<String?>): String? = value.receive()
            suspend fun safe(value: ReceiveChannel<Int>?): Int? = value?.receive()
            class Local { fun receive(): String = "local" }
            fun ordinary(value: Local): String = value.receive()
            """
        let catalogPath = "kotlinx/coroutines/channels/ReceiveChannel.kt"
        let ctx = try kirContext(from: source, bundledStdlibFiles: authored ? [catalogPath] : [])
        let sema = try #require(ctx.sema)
        let package = ["kotlinx", "coroutines", "channels"].map(ctx.interner.intern)
        let fqName = package + [ctx.interner.intern("ReceiveChannel")]
        let aliases = sema.symbols.lookupAll(fqName: fqName)
        try #require(aliases.count == 1)
        let alias = try #require(aliases.first)
        let info = try #require(sema.symbols.symbol(alias))
        #expect(info.kind == .typeAlias)
        #expect(info.flags.contains(.synthetic) != authored)
        #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
            == (authored ? "__bundled_" + catalogPath : nil))
        let parameters = sema.symbols.typeAliasTypeParameters(for: alias)
        try #require(parameters.count == 1)
        let parameter = try #require(parameters.first)
        let channel = try #require(sema.symbols.lookupNominal(fqName: package + [ctx.interner.intern("Channel")]))
        let underlying = try #require(sema.symbols.typeAliasUnderlyingType(for: alias))
        #expect(underlying == sema.types.make(.classType(ClassType(
            classSymbol: channel,
            args: [.invariant(sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull))))],
            nullability: .nonNull
        ))))
        let ast = try #require(ctx.ast)
        let path = try #require(ctx.options.inputs.first)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "receive"
            default: return false
            }
        }
        #expect(calls.count == 3)
        let chosen = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        // The declaration-free Channel compatibility path may defer receive
        // selection to KIR. Require actual result types and the same checked
        // physical calls rather than assuming an ordinary Sema binding.
        #expect(Set(calls.compactMap { sema.bindings.exprType(for: $0) }) == [
            sema.types.makeNullable(sema.types.stringType),
            sema.types.makeNullable(sema.types.intType),
            sema.types.stringType,
        ])
        #expect(chosen.contains { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) == ["Local", "receive"] })
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let kir = try #require(ctx.kir)
        let receives = kir.arena.declarations.flatMap { declaration -> [KIRInstruction] in
            guard case let .function(function) = declaration else { return [] }
            return function.body
        }.compactMap { instruction -> (Int, Bool)? in
            guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_channel_receive" else { return nil }
            return (arguments.count, canThrow)
        }
        #expect(receives.count == 2)
        #expect(receives.allSatisfy { ($0.0 == 1 || $0.0 == 2) && $0.1 })

        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "KSwiftKStdlib",
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false,
            includeSyntheticNominalAnchors: true, includePrecomputedStdlibSynthesis: true
        ).filter { $0.fqName == "kotlinx.coroutines.channels.ReceiveChannel" }
        try #require(records.count == 1)
        let record = try #require(records.first)
        #expect(record.kind == .typeAlias)
        #expect(record.typeSignature?.contains("kotlinx.coroutines.channels.Channel") == true)
        #expect(MetadataDecoder().decode(encoder.serializeCompactIndexed(records)).first?.typeSignature == record.typeSignature)
    }
}
