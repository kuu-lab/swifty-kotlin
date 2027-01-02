@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineAPIShapeTests {
    @Test
    func syntheticCoroutineRegistrationKeepsParameterIdentityAndOrder() throws {
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let ownerName = interner.intern("Owner")
        let owner = symbols.define(
            kind: .class, name: ownerName, fqName: [ownerName],
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        let ownerType = types.make(.classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        )))
        let parameters = [(name: "first", type: types.intType), (name: "second", type: types.booleanType)]
        let memberPath = [ownerName, interner.intern("member")]
        let packageName = interner.intern("testPackage")
        _ = symbols.define(
            kind: .package, name: packageName, fqName: [packageName],
            declSite: nil, visibility: .public, flags: [.synthetic]
        )
        let extensionPath = [packageName, interner.intern("extensionMember")]
        let topLevelPath = [packageName, interner.intern("topLevel")]
        let factorySuffix = "$factoryFirst"
        let constructorPath = [ownerName, interner.intern("<init>")]
        for _ in 0 ..< 2 {
            phase.registerSyntheticCoroutineMember(
                ownerSymbol: owner, ownerType: ownerType, name: "member",
                returnType: types.unitType, parameters: parameters,
                symbols: symbols, interner: interner
            )
            phase.registerSyntheticPackageExtensionFunctionIfAbsent(
                named: "extensionMember", packageFQName: [packageName], receiverType: ownerType,
                externalLinkName: "testExtension", returnType: types.unitType,
                parameters: parameters, symbols: symbols, interner: interner
            )
            phase.registerSyntheticCoroutineTopLevelFunction(
                named: "topLevel", packageFQName: [packageName],
                parameters: parameters, returnType: types.unitType,
                externalLinkName: "testTopLevel", valueParameterFQNameSuffixes: [factorySuffix],
                symbols: symbols, interner: interner
            )
            phase.registerSyntheticCoroutineConstructor(
                ownerSymbol: owner, ownerType: ownerType, externalLinkName: "testConstructor",
                parameters: parameters, symbols: symbols, interner: interner
            )
            for path in [memberPath, extensionPath, topLevelPath, constructorPath] {
                let candidates = symbols.lookupAll(fqName: path)
                try #require(candidates.count == 1)
                let function = try #require(candidates.first)
                let signature = try #require(symbols.functionSignature(for: function))
                if path == extensionPath || path == topLevelPath {
                    #expect(symbols.symbol(function)?.flags == [.synthetic])
                    #expect(symbols.externalLinkName(for: function) == (path == topLevelPath ? "testTopLevel" : "testExtension"))
                }
                #expect(signature.parameterTypes == parameters.map(\.type))
                #expect(signature.valueParameterHasDefaultValues == [false, false])
                #expect(signature.valueParameterIsVararg == [false, false])
                try #require(signature.valueParameterSymbols.count == parameters.count)
                for (index, pair) in zip(parameters, signature.valueParameterSymbols).enumerated() {
                    let (parameter, symbolID) = pair
                    let symbol = try #require(symbols.symbol(symbolID))
                    let name = interner.intern(parameter.name)
                    #expect(symbol.kind == .valueParameter)
                    #expect(symbol.visibility == .private)
                    #expect(symbol.flags == [.synthetic])
                    #expect(symbol.name == name)
                    let suffix = path == topLevelPath && index == 0 ? interner.intern(factorySuffix) : name
                    #expect(symbol.fqName == path + [suffix])
                    #expect(symbols.parentSymbol(for: symbolID) == function)
                    #expect(symbols.lookupAll(fqName: path + [suffix]) == [symbolID])
                }
            }
        }
    }

    @Test
    func coroutineContextCompositionClassifierRequiresDeclaredFQNames() {
        let interner = StringInterner()
        let names = KnownCompilerNames(interner: interner)
        let acceptedNames = [
            "CoroutineContext", "CoroutineDispatcher", "CoroutineName",
            "CoroutineExceptionHandler", "Job",
        ]
        let acceptedFQNames: Set<[String]> = [
            ["kotlin", "coroutines", "CoroutineContext"],
            ["kotlinx", "coroutines", "CoroutineDispatcher"],
            ["kotlinx", "coroutines", "CoroutineName"],
            ["kotlinx", "coroutines", "CoroutineExceptionHandler"],
            ["kotlinx", "coroutines", "Job"],
        ]
        let packageRows = [
            ["kotlin", "coroutines"],
            ["kotlin", "coroutines", "nested"],
            ["kotlinx", "coroutines"],
            ["kotlinx", "coroutines", "nested"],
            ["kotlinx", "coroutinesExtra"],
            ["kotlinx"],
            ["custom"],
        ]
        for package in packageRows {
            for name in acceptedNames + ["Deferred", "CoroutineScope", "job", "CoroutineContextExtra"] {
                let symbol = SemanticSymbol(
                    id: SymbolID(rawValue: 0), kind: .class, name: interner.intern(name),
                    fqName: (package + [name]).map(interner.intern),
                    declSite: nil, visibility: .public, flags: []
                )
                #expect(names.isCoroutineContextLikeSymbol(symbol) == acceptedFQNames.contains(package + [name]))
            }
        }
    }

    @Test
    func unrelatedJobNameUsesItsDeclaredOperator() throws {
        let ctx = try semaContext(from: """
        package custom
        class Job {
            operator fun plus(other: Job): Int = 42
        }
        fun test(left: Job, right: Job): Int = left + right
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let addition = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            if case .binary(.add, _, _, _) = expr { return true }
            return false
        })
        #expect(sema.bindings.exprType(for: addition) == sema.types.intType)
        let binding = try #require(sema.bindings.callBinding(for: addition))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.fqName == ["custom", "Job", "plus"].map(ctx.interner.intern))
    }

    @Test
    func dispatcherBootstrapRetainsBothRuntimeMemberSignatures() throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.CoroutineContext
        import kotlin.coroutines.Continuation
        import kotlinx.coroutines.CoroutineDispatcher
        fun <T> direct(dispatcher: CoroutineDispatcher, continuation: Continuation<T>): Continuation<T> =
            dispatcher.interceptContinuation(continuation)
        fun plusDirect(dispatcher: CoroutineDispatcher, context: CoroutineContext): CoroutineContext =
            dispatcher.plus(context)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        for (name, methodName, link) in [("direct", "interceptContinuation", "kk_continuation_interceptor_intercept_continuation"),
                                         ("plusDirect", "plus", "kk_context_plus")] {
            let members = sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "CoroutineDispatcher", methodName].map(ctx.interner.intern))
            try #require(members.count == 1)
            let member = members[0]
            #expect(sema.symbols.isSyntheticStubSymbol(member))
            #expect(sema.symbols.externalLinkName(for: member) == link)
            let function = try #require(findAllKIRFunctions(in: module).first { ctx.interner.resolve($0.name) == name })
            #expect(function.body.contains { instruction in
                if case let .call(symbol, callee, arguments, result, canThrow, _, _, _) = instruction {
                    return symbol == member && ctx.interner.resolve(callee) == link
                        && arguments.count == 2 && result != nil && !canThrow
                }
                return false
            })
        }
    }

    @Test
    func internalCoroutineDispatchAndStackTraceHelpersResolve() throws {
        let ctx = try semaContext(from: """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        import kotlin.coroutines.*
        import kotlinx.coroutines.*
        import kotlinx.coroutines.internal.isDispatchNeeded
        import kotlinx.coroutines.internal.recoverStackTrace

        fun recover(exception: Throwable, continuation: Continuation<*>): Throwable =
            recoverStackTrace(exception, continuation)

        fun dispatchNeeded(context: CoroutineContext): Boolean = isDispatchNeeded(context)
        fun dispatcherMethod(dispatcher: CoroutineDispatcher, context: CoroutineContext): Boolean =
            dispatcher.isDispatchNeeded(context)
        fun <T> direct(dispatcher: CoroutineDispatcher, continuation: Continuation<T>): Continuation<T> =
            dispatcher.interceptContinuation(continuation)
        fun <T> CoroutineDispatcher.implicit(continuation: Continuation<T>): Continuation<T> =
            interceptContinuation(continuation)
        fun <T> indirect(interceptor: ContinuationInterceptor, continuation: Continuation<T>): Continuation<T> =
            interceptor.interceptContinuation(continuation)
        class LocalDispatcher : CoroutineDispatcher() {
            override fun dispatch(context: CoroutineContext, block: java.lang.Runnable) = block.run()
        }
        fun <T> inherited(dispatcher: LocalDispatcher, continuation: Continuation<T>): Continuation<T> =
            dispatcher.interceptContinuation(continuation)
        fun plusDirect(dispatcher: CoroutineDispatcher, context: CoroutineContext): CoroutineContext =
            dispatcher.plus(context)
        fun plusInherited(dispatcher: LocalDispatcher, context: CoroutineContext): CoroutineContext =
            dispatcher.plus(context)
        class CustomPlusDispatcher : CoroutineDispatcher() {
            override fun dispatch(context: CoroutineContext, block: java.lang.Runnable) = block.run()
            override operator fun plus(context: CoroutineContext): CoroutineContext = context
        }
        fun plusCustom(dispatcher: CustomPlusDispatcher, context: CoroutineContext): CoroutineContext =
            dispatcher + context
        """, frontendFlags: ["jobs=2"], includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = ["kotlinx", "coroutines", "CoroutineDispatcher", "interceptContinuation"].map(ctx.interner.intern)
        let members = sema.symbols.lookupAll(fqName: path)
        try #require(members.count == 1)
        let member = members[0]
        let signature = try #require(sema.symbols.functionSignature(for: member))
        let file = try #require(sema.symbols.sourceFileID(for: member))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlinx/coroutines/CoroutineDispatcher.kt")
        #expect(!sema.symbols.isSyntheticStubSymbol(member))
        #expect(sema.symbols.externalLinkName(for: member) == "kk_continuation_interceptor_intercept_continuation")
        #expect(sema.symbols.symbol(member)?.flags.contains(.finalMember) == true)
        #expect(sema.symbols.symbol(member)?.flags.contains(.overrideMember) == true)
        try #require(signature.typeParameterSymbols.count == 1)
        #expect(sema.symbols.symbol(signature.typeParameterSymbols[0])?.declSite?.start.file == file)
        #expect(signature.classTypeParameterCount == 0)
        #expect(signature.parameterTypes == [signature.returnType])
        let bindings = sema.bindings.callBindings.filter { id, binding in
            guard let range = ast.arena.exprRange(id) else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user && binding.chosenCallee == member
        }
        #expect(bindings.count == 3)
        let inheritedContract = ["kotlin", "coroutines", "ContinuationInterceptor", "interceptContinuation"].map(ctx.interner.intern)
        let contract = try #require(sema.symbols.lookupAll(fqName: inheritedContract).first)
        #expect(sema.bindings.callBindings.filter { id, binding in
            guard let range = ast.arena.exprRange(id) else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user && binding.chosenCallee == contract
        }.count == 1)

        let ownerPath = Array(path.dropLast())
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerPath))
        let plusPath = ownerPath + [ctx.interner.intern("plus")]
        let plusMembers = sema.symbols.lookupAll(fqName: plusPath)
        try #require(plusMembers.count == 1)
        let plus = plusMembers[0]
        #expect(sema.symbols.sourceFileID(for: plus) == file)
        #expect(!sema.symbols.isSyntheticStubSymbol(plus))
        #expect(sema.symbols.externalLinkName(for: plus) == "kk_context_plus")
        #expect(sema.symbols.symbol(plus)?.flags.contains(.finalMember) == false)
        #expect(sema.symbols.symbol(plus)?.flags.contains(.overrideMember) == true)
        let dispatch = try #require(sema.symbols.lookupAll(fqName: ownerPath + [ctx.interner.intern("dispatch")]).first)
        let dispatchNeeded = try #require(sema.symbols.lookupAll(fqName: ownerPath + [ctx.interner.intern("isDispatchNeeded")]).first)
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        // These are the already-published slots, not a new artificial ordering.
        #expect(layout.vtableSize == 5)
        #expect(layout.vtableSlots[member] == 0)
        #expect(layout.vtableSlots[plus] == 1)
        #expect(layout.vtableSlots[dispatch] == 2)
        #expect(layout.vtableSlots[dispatchNeeded] == 3)
        let local = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("LocalDispatcher")]))
        let custom = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("CustomPlusDispatcher")]))
        let customPlus = try #require(sema.symbols.lookupAll(fqName: ["CustomPlusDispatcher", "plus"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.callBindings.filter { id, binding in
            guard let range = ast.arena.exprRange(id) else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user && binding.chosenCallee == customPlus
        }.count == 1)
        for nominal in [local, custom] {
            let implementations = kirVtableImplementations(for: nominal, sema: sema)
            #expect(implementations.first { $0.slot == 0 }?.implementation == member)
            #expect(implementations.first { $0.slot == 1 }?.implementation == (nominal == local ? plus : customPlus))
        }

        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(symbols: sema.symbols, types: sema.types,
            moduleName: ctx.options.moduleName, interner: ctx.interner,
            functionLinkNames: [:], includeNonPublic: true, includeSynthetic: false,
            includeSyntheticNominalAnchors: true, includePrecomputedStdlibSynthesis: true)
        let dispatcherRecords = records.filter { ["kotlinx.coroutines.CoroutineDispatcher.interceptContinuation", "kotlinx.coroutines.CoroutineDispatcher.plus", "kotlinx.coroutines.CoroutineDispatcher"].contains($0.fqName) }
        try #require(dispatcherRecords.count == 3)
        let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(dispatcherRecords))
        try #require(decoded.count == 3)
        let record = try #require(decoded.first { $0.fqName.hasSuffix(".interceptContinuation") })
        #expect(record.externalLinkName == "kk_continuation_interceptor_intercept_continuation")
        #expect(record.arity == 1)
        #expect(record.callableTypeParameterSignatures.count == 1)
        #expect(record.modality == .final && record.isOverride)
        let plusRecord = try #require(decoded.first { $0.fqName.hasSuffix(".plus") })
        #expect(plusRecord.externalLinkName == "kk_context_plus")
        #expect(plusRecord.arity == 1 && plusRecord.modality == .open && plusRecord.isOverride && plusRecord.isOperator)
        let ownerRecord = try #require(decoded.first { $0.fqName == "kotlinx.coroutines.CoroutineDispatcher" })
        let encodedSlots = try #require(ownerRecord.vtableSlots)
        #expect(encodedSlots.split(separator: "|").contains { $0.contains(".interceptContinuation#") && $0.hasSuffix("@0") })
        #expect(encodedSlots.split(separator: "|").contains { $0.contains(".plus#") && $0.hasSuffix("@1") })

        try BuildKIRPhase().run(ctx)
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let functions = findAllKIRFunctions(in: module)
        func userFunction(_ name: String) throws -> KIRFunction {
            try #require(functions.first { function in
                ctx.interner.resolve(function.name) == name && function.sourceRange.map {
                    ctx.sourceManager.origin(of: $0.start.file) == .user
                } == true
            })
        }
        for (name, link) in [("direct", "kk_continuation_interceptor_intercept_continuation"),
                             ("implicit", "kk_continuation_interceptor_intercept_continuation"),
                             ("plusDirect", "kk_context_plus")] {
            let function = try userFunction(name)
            let calls = function.body.filter {
                if case let .call(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == link
                }
                return false
            }
            #expect(calls.count == 1, "\(name): \(function.body)")
            if let call = calls.first,
               case let .call(_, _, arguments, result, canThrow, thrown, _, _) = call {
                #expect(arguments.count == 2)
                #expect(result != nil && !canThrow && thrown == nil)
            }
        }
        for (name, link, slot) in [("inherited", "kk_continuation_interceptor_intercept_continuation", 0),
                                   ("plusInherited", "kk_context_plus", 1)] {
            let function = try userFunction(name)
            let calls = function.body.filter {
                if case let .virtualCall(_, callee, _, _, _, _, _, _) = $0 {
                    return ctx.interner.resolve(callee) == link
                }
                return false
            }
            try #require(calls.count == 1, "\(name)")
            if case let .virtualCall(_, _, _, arguments, result, canThrow, thrown, dispatch) = calls[0] {
                #expect(arguments.count == 1 && result != nil && !canThrow && thrown == nil)
                #expect(dispatch == .vtable(slot: slot))
            }
        }
        let customFunction = try userFunction("plusCustom")
        #expect(customFunction.body.contains { instruction in
            switch instruction {
            case let .call(symbol, callee, _, _, _, _, _, _):
                return symbol == customPlus && ctx.interner.resolve(callee) != "kk_context_plus"
            case let .virtualCall(symbol, _, _, _, _, _, _, dispatch):
                return symbol == customPlus && dispatch == .vtable(slot: 1)
            default: return false
            }
        })
        let indirect = try userFunction("indirect")
        let indirectCalls = indirect.body.filter {
            if case let .virtualCall(symbol, _, _, _, _, _, _, _) = $0 { return symbol == contract }
            return false
        }
        try #require(indirectCalls.count == 1)
        if case let .virtualCall(_, _, _, arguments, result, canThrow, _, dispatch) = indirectCalls[0] {
            #expect(arguments.count == 1 && result != nil && canThrow)
            switch dispatch {
            case .itable(_, let methodSlot), .itableDynamic(_, let methodSlot): #expect(methodSlot == 0)
            default: Issue.record("Expected the existing ContinuationInterceptor interface ABI slot")
            }
        }
    }

    @Test
    func localInvisibleSuppressionAllowsWildcardInternalCoroutineImport() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.internal.*

        fun recover(exception: Throwable, continuation: Continuation<*>): Throwable = try {
            @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            recoverStackTrace(exception, continuation)
        } catch (_: Throwable) {
            exception
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func localInvisibleSuppressionOnlyCoversTheCoroutineCall() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.internal.recoverStackTrace

        fun recover(exception: Throwable, continuation: Continuation<*>): Throwable = try {
            @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            recoverStackTrace(exception, continuation)
        } catch (_: Throwable) {
            exception
        }
        """, expecting: [.error("KSWIFTK-SEMA-0044")], includeStdlib: true, allowDefaultStdlibLibrary: false)
        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(ctx.sourceManager.lineColumn(of: range.start).line == 2)
    }

    @Test
    func wildcardInternalCoroutineImportStillChecksUnsuppressedUse() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.internal.*

        fun recover(exception: Throwable, continuation: Continuation<*>): Throwable =
            recoverStackTrace(exception, continuation)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func fullyQualifiedInternalCoroutineCallsResolveUnderUseSiteSuppression() throws {
        // KUU-3920: ktor-utils reaches `kotlinx.coroutines.internal` by FQN
        // under @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE"), both at
        // expression position and on a local `val` declaration.
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*

        fun recoverBridged(exception: Throwable, continuation: Continuation<*>): Throwable = try {
            @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            kotlinx.coroutines.internal.recoverStackTrace(exception, continuation)
        } catch (_: Throwable) {
            exception
        }

        fun recoverDeclared(exception: Throwable): Throwable {
            @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            val recovered = kotlinx.coroutines.internal.recoverStackTrace(exception)
            return recovered
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func coroutineScopeExtensionCanCallBundledLaunchImplicitlyFromSource() throws {
        try assertCoroutineScopeCanCallBundledLaunch(useArtifact: false)
    }

    @Test
    func coroutineScopeExtensionCanCallBundledLaunchImplicitlyFromKlib() throws {
        TestStdlibCache.shared.prepare()
        try assertCoroutineScopeCanCallBundledLaunch(useArtifact: true)
    }

    private func assertCoroutineScopeCanCallBundledLaunch(useArtifact: Bool) throws {
        // KUU-3036: the bundled external extension must remain available
        // through a CoroutineScope extension's implicit receiver.
        let ctx = makeContextFromSource("""
        import kotlin.coroutines.*
        import kotlinx.coroutines.*

        fun CoroutineScope.launchWithContext(context: CoroutineContext): Job = launch(context) {
            val receiver: CoroutineScope = this
            println(receiver.coroutineContext)
        }

        fun CoroutineScope.launchWithDefaults(): Job = launch {
            val receiver: CoroutineScope = this
            println(receiver.coroutineContext)
        }
        """, emit: useArtifact ? .executable : .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        if useArtifact {
            #expect(ctx.options.stdlibLibraryPath != nil, "Expected the test stdlib artifact to be loaded")
        }
        try runSema(ctx)

        let sema = try #require(ctx.sema)
        let launchFQName = ["kotlinx", "coroutines", "launch"].map(ctx.interner.intern)
        let launches = sema.symbols.lookupAll(fqName: launchFQName)
        #expect(launches.count == 1, "Expected one bundled launch declaration, got: \(launches)")
        let launch = try #require(launches.first)
        let launchSignature = try #require(sema.symbols.functionSignature(for: launch))
        let extensionSymbol = try #require(ctx.symbol("launchWithContext"))
        let extensionSignature = try #require(sema.symbols.functionSignature(for: extensionSymbol))
        let extensionReceiver = try #require(extensionSignature.receiverType)
        #expect(launchSignature.receiverType == extensionReceiver)
        #expect(launchSignature.parameterTypes.count == 3)
        #expect(launchSignature.valueParameterHasDefaultValues == [true, true, false])
        if launchSignature.parameterTypes.count == 3,
           case let .functionType(block) = sema.types.kind(of: launchSignature.parameterTypes[2])
        {
            #expect(block.receiver == extensionReceiver)
            #expect(block.isSuspend)
            #expect(block.returnType == sema.types.unitType)
        } else {
            Issue.record("Expected launch's bundled block to be a suspend CoroutineScope receiver function")
        }
        #expect(
            !ctx.diagnostics.hasError,
            "Unexpected errors for implicit CoroutineScope.launch calls (artifact: \(useArtifact)): \(ctx.diagnostics.diagnostics)"
        )
    }
}

@Suite
struct CoroutineContextElementKeySourceTests {
    @Test
    func userKeyValueIsChosenAndUnrelatedObjectRejected() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        import kotlin.coroutines.CoroutineContext
        object Key : CoroutineContext.Key<Element>
        class Element : CoroutineContext.Element {
            override val key: CoroutineContext.Key<*> = Key
        }
        object Wrong
        class BadElement : CoroutineContext.Element {
            override val key: CoroutineContext.Key<*> = Wrong
        }
        """
        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0468", atLeast: true)], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(context.options.stdlibLibraryPath != nil)
        let errors = context.errorDiagnostics
        #expect(errors.count == 1, "\(errors)")
        #expect(errors.first?.code == "KSWIFTK-SEMA-0468")
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let keyObject = try #require(context.symbol("Key"))
        let boundKeyReferences = ast.arena.exprs.enumerated().compactMap { index, expression -> SymbolID? in
            guard case let .nameRef(name, range) = expression,
                  context.interner.resolve(name) == "Key",
                  context.sourceManager.origin(of: range.start.file) == .user else { return nil }
            return sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(index)))
        }
        #expect(boundKeyReferences.contains(keyObject))
    }

    @Test
    func baseContextBridgeSlotsAndSignatures() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.CoroutineContext
        object Key : CoroutineContext.Key<Element>
        class Element : CoroutineContext.Element {
            override val key: CoroutineContext.Key<*> = Key
        }
        fun lookup(context: CoroutineContext) {
            val indexed: Element? = context[Key]
            val explicit: Element? = context.get(Key)
            val removed: CoroutineContext = context.minusKey(Key)
            val combined: CoroutineContext = context.plus(Element())
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let context = try #require(ctx.symbol("kotlin.coroutines.CoroutineContext"))
        let layout = try #require(sema.symbols.nominalLayout(for: context))
        let members: [(String, Int)] = [("get", 0), ("plus", 2), ("minusKey", 3)]
        for (name, slot) in members {
            let member = try #require(sema.symbols.lookup(
                fqName: ["kotlin", "coroutines", "CoroutineContext", name].map(ctx.interner.intern)
            ))
            #expect(layout.vtableSlots[member] == slot)
            #expect(sema.symbols.functionSignature(for: member)?.receiverType != nil)
        }
    }

    @Test
    func contextIndexInfersElementFromCompanionKey() throws {
        let source = """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*

        @OptIn(ExperimentalCoroutinesApi::class)
        fun lookup(ctx: CoroutineContext) {
            val job: Job? = ctx[Job]
            val explicitJob: Job? = ctx[Job.Key]
            val id: CoroutineId? = ctx[CoroutineId]
            val explicitId: CoroutineId? = ctx[CoroutineId.Key]
            val interceptor: ContinuationInterceptor? = ctx[ContinuationInterceptor]
        }

        fun composed(job: Job) {
            val ctx = EmptyCoroutineContext + job
            val found: Job? = ctx[Job]
        }

        fun concreteEmptyContext() {
            val job: Job? = EmptyCoroutineContext[Job]
            val interceptor: ContinuationInterceptor? = EmptyCoroutineContext[ContinuationInterceptor]
        }

        @OptIn(ExperimentalCoroutinesApi::class)
        fun main() = runBlocking {
            val job: Job? = coroutineContext[Job]
            val id: CoroutineId? = coroutineContext[CoroutineId]
            val explicitId: CoroutineId? = coroutineContext[CoroutineId.Key]
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let accesses = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .indexedAccess(_, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(accesses.count == 11)
        var concreteEmptyAccesses = 0
        for access in accesses {
            let binding = try #require(sema.bindings.callBinding(for: access))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let calleeFQName = callee.fqName.map(ctx.interner.resolve)
            if calleeFQName == ["kotlin", "coroutines", "EmptyCoroutineContext", "get"] {
                concreteEmptyAccesses += 1
            } else {
                #expect(calleeFQName == ["kotlin", "coroutines", "CoroutineContext", "get"])
            }
            #expect(binding.substitutedTypeArguments.count == 1)
            let element = try #require(binding.substitutedTypeArguments.first)
            #expect(sema.bindings.exprTypes[access] == sema.types.makeNullable(element))
        }
        #expect(concreteEmptyAccesses == 2)
    }

    @Test(arguments: ["", "Named"])
    func genericIndexAcceptsCompanionValue(companionName: String) throws {
        let source = """
        interface Token<T>
        class Item {
            companion object \(companionName) : Token<Item>
        }
        class Lookup {
            operator fun <T> get(key: Token<T>): T? = null
        }
        fun lookup(value: Lookup): Item? = value[Item]
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func genericIndexRejectsCompanionWithoutKeySupertype() throws {
        let source = """
        interface Token<T>
        class Item {
            companion object Named
        }
        class Lookup {
            operator fun <T> get(key: Token<T>): T? = null
        }
        fun lookup(value: Lookup): Item? = value[Item]
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    struct ElementMemberExpectation: Sendable {
        let name: String
        let expectedKind: SymbolKind
    }

    @Test(arguments: [
        ElementMemberExpectation(name: "key", expectedKind: .property),
        ElementMemberExpectation(name: "get", expectedKind: .function),
        ElementMemberExpectation(name: "fold", expectedKind: .function),
        ElementMemberExpectation(name: "minusKey", expectedKind: .function),
    ])
    func elementMembersHaveOneSourceOwner(expectation: ElementMemberExpectation) throws {
        let ctx = try semaContext(from: "import kotlin.coroutines.CoroutineContext", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "CoroutineContext", "Element", expectation.name].map(ctx.interner.intern)
        let members = sema.symbols.lookupAll(fqName: fqName)
        #expect(members.count == 1)
        let member = try #require(members.first)
        let info = try #require(sema.symbols.symbol(member))
        #expect(info.kind == expectation.expectedKind)
        #expect(!info.flags.contains(.synthetic))
        #expect(info.declSite != nil)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(sema.symbols.externalLinkName(for: member) == nil)
        let file = try #require(sema.symbols.sourceFileID(for: member))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/coroutines/CoroutineContext.kt")
    }

    @Test
    func keyIsAnOverridableSourceProperty() throws {
        let source = """
        import kotlin.coroutines.AbstractCoroutineContextElement
        import kotlin.coroutines.CoroutineContext

        class Item : AbstractCoroutineContextElement(Key) {
            companion object Key : CoroutineContext.Key<Item>
            override val key: CoroutineContext.Key<*> get() = Key
        }

        fun key(item: AbstractCoroutineContextElement): CoroutineContext.Key<*> = item.key
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "AbstractCoroutineContextElement", "key"].map(ctx.interner.intern)
        let key = try #require(sema.symbols.lookup(fqName: fqName))
        let info = try #require(sema.symbols.symbol(key))
        #expect(info.kind == .property)
        #expect(!info.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: key))
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/coroutines/CoroutineContextImpl.kt")
    }

    struct NestedClassifierImportCase: Sendable {
        let qualifier: String
        let importClause: String
    }

    @Test(arguments: [
        NestedClassifierImportCase(qualifier: "Outer", importClause: "import nested.Outer"),
        NestedClassifierImportCase(qualifier: "Alias", importClause: "import nested.Outer as Alias"),
    ])
    func importedClassifierCanQualifyNestedSupertype(testCase: NestedClassifierImportCase) throws {
        let declaration = """
        package nested
        interface Outer {
            interface Marker
        }
        """
        let source = """
        \(testCase.importClause)
        class Item : \(testCase.qualifier).Marker
        fun marker(): \(testCase.qualifier).Marker = Item()
        """
        let ctx = try semaContext(from: [declaration, source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let marker = try #require(ctx.symbol("nested.Outer.Marker"))
        let item = try #require(ctx.symbol("Item"))
        #expect(sema.symbols.directSupertypes(for: item).contains(marker))
    }

    @Test
    func wildcardPackageDoesNotReplaceQualifiedSupertypePrefix() throws {
        let imported = """
        package imported.collision
        interface Marker
        """
        let qualified = """
        package collision
        interface Marker
        """
        let source = """
        import imported.collision.*
        class Item : collision.Marker
        fun marker(): collision.Marker = Item()
        """
        let ctx = try semaContext(from: [imported, qualified, source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let marker = try #require(ctx.symbol("collision.Marker"))
        let unrelated = try #require(ctx.symbol("imported.collision.Marker"))
        let item = try #require(ctx.symbol("Item"))
        let supertypes = sema.symbols.directSupertypes(for: item)
        #expect(supertypes.contains(marker))
        #expect(!supertypes.contains(unrelated))
    }
}

extension CoroutineAPIShapeTests {
    @Test
    func declaredFlowBuilderOwnsSourceAndImportedSignature() throws {
        let source = makeContextFromSource("fun noop() {}", includeStdlib: false)
        _ = source.sourceManager.addFile(
            path: "__bundled_flow_owner.kt",
            contents: Data("""
            package kotlinx.coroutines.flow
            public interface Flow<out T>
            public interface FlowCollector<in T>
            public external fun <T> flow(block: suspend FlowCollector<T>.() -> Unit): Flow<T>
            """.utf8),
            origin: .bundledStdlib
        )
        try runFrontend(source)
        let interner = source.interner
        let pkg = ["kotlinx", "coroutines", "flow"].map(interner.intern)
        let name = interner.intern("flow")
        let path = pkg + [name]
        let key = BundledMemberKey(ownerFQName: pkg, name: name, arity: 1)
        let sourceIndex = BundledDeclarationIndex.build(
            ast: try #require(source.ast), sourceManager: source.sourceManager, interner: interner
        )
        #expect(sourceIndex.contains(key))
        let encoded = PrecomputedBundledMemberIndex.encode(keys: [key], interner: interner)
        let imported = try #require(PrecomputedBundledMemberIndex(data: encoded, interner: interner))
        let otherOwner = ["example"].map(interner.intern)
        let cases: [(mode: String, index: BundledDeclarationIndex)] = [
            ("source", sourceIndex),
            ("imported", BundledDeclarationIndex(importedMemberIndex: imported)),
            ("imported raw", BundledDeclarationIndex(importedMemberIndex: imported)),
            ("other arity", BundledDeclarationIndex(keys: [
                BundledMemberKey(ownerFQName: pkg, name: name, arity: 2),
            ])),
            ("other owner", BundledDeclarationIndex(keys: [
                BundledMemberKey(ownerFQName: otherOwner, name: name, arity: 1),
            ])),
            ("bare", .empty),
        ]
        for row in cases {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            _ = phase.ensureSyntheticCoroutinePackage(pkg, symbols: symbols, interner: interner)
            let flow = phase.ensureInterfaceSymbol(named: "Flow", in: pkg, symbols: symbols, interner: interner)
            let collector = phase.ensureInterfaceSymbol(named: "FlowCollector", in: pkg, symbols: symbols, interner: interner)
            let raw = nominalType(flow, types: types)
            let rawBlock = types.make(.functionType(FunctionType(
                params: [], returnType: types.unitType, isSuspend: true
            )))
            var context = SyntheticCoroutineRegistryContext(
                symbols: symbols, types: types, interner: interner,
                bundledIndex: row.index, projectsCoroutineContextIsActive: false
            )
            context.flowPkg = pkg
            context.flowRawType = raw
            context.flowBuilderLambdaType = rawBlock
            var declared: SymbolID?
            var declaredSignature: FunctionSignature?
            if row.mode == "imported" {
                let id = symbols.define(
                    kind: .function, name: name, fqName: path, declSite: nil,
                    visibility: .public, flags: [.importedLibrary]
                )
                let binder = symbols.define(
                    kind: .typeParameter, name: interner.intern("T"), fqName: path + [interner.intern("T")],
                    declSite: nil, visibility: .private, flags: [.importedLibrary]
                )
                symbols.setParentSymbol(id, for: binder)
                let element = types.make(.typeParam(TypeParamType(symbol: binder)))
                let typedCollector = types.make(.classType(ClassType(classSymbol: collector, args: [.invariant(element)])))
                let typedFlow = types.make(.classType(ClassType(classSymbol: flow, args: [.invariant(element)])))
                let block = types.make(.functionType(FunctionType(
                    receiver: typedCollector, params: [], returnType: types.unitType, isSuspend: true
                )))
                let signature = FunctionSignature(parameterTypes: [block], returnType: typedFlow, typeParameterSymbols: [binder])
                symbols.setFunctionSignature(signature, for: id)
                declared = id
                declaredSignature = signature
            } else if row.mode == "imported raw" {
                let id = symbols.define(
                    kind: .function, name: name, fqName: path, declSite: nil,
                    visibility: .public, flags: [.synthetic, .importedLibrary]
                )
                let signature = FunctionSignature(parameterTypes: [rawBlock], returnType: raw)
                symbols.setFunctionSignature(signature, for: id)
                symbols.setExternalLinkName("kk_flow_create", for: id)
                declared = id
                declaredSignature = signature
            }
            for _ in 0 ..< 2 {
                phase.registerCoroutineBuilderStubs(context: &context)
                let candidates = symbols.lookupAll(fqName: path)
                if row.mode == "source" {
                    #expect(candidates.isEmpty)
                } else if let declared {
                    #expect(candidates == [declared])
                    #expect(symbols.functionSignature(for: declared) == declaredSignature)
                    if row.mode == "imported raw" {
                        #expect(symbols.externalLinkName(for: declared) == "kk_flow_create")
                        #expect(symbols.symbol(declared)?.flags.contains(.synthetic) == true)
                    } else {
                        #expect(!symbols.isSyntheticStubSymbol(declared))
                    }
                } else {
                    try #require(candidates.count == 1)
                    let candidate = try #require(candidates.first)
                    #expect(symbols.isSyntheticStubSymbol(candidate))
                    #expect(symbols.externalLinkName(for: candidate) == "kk_flow_create")
                    #expect(symbols.functionSignature(for: candidate)?.parameterTypes == [rawBlock])
                    #expect(symbols.functionSignature(for: candidate)?.returnType == raw)
                }
            }
        }
    }

    @Test(arguments: [false, true])
    func bootstrapLauncherScopeBlocksKeepExactSignatures(hasSourceWithContext: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        let withContextPath = ["kotlinx", "coroutines", "withContext"].map(interner.intern)
        let index = hasSourceWithContext ? BundledDeclarationIndex(keys: [
            BundledMemberKey(ownerFQName: Array(withContextPath.dropLast()), name: withContextPath.last!, arity: 2),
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
        phase.registerContinuationStubs(context: &context)
        let scopeType = try #require(context.coroutineScopeType)
        let rows: [(name: String, parameterNames: [[String]])] = [
            ("runBlocking", [["block"]]),
            ("launch", [["block"], ["context", "block"], ["start", "block"]]),
            ("async", [["block"], ["start", "block"]]),
        ] + (hasSourceWithContext ? [] : [("withContext", [["context", "block"]])])
        var previousIDs: [SymbolID] = []
        for pass in 0 ..< 2 {
            phase.registerCoroutineLauncherStubs(context: &context)
            let before = symbols.lookupAll(fqName: withContextPath)
            let signatures = before.map { symbols.functionSignature(for: $0) }
            #expect(before.count == (hasSourceWithContext ? 0 : 1))
            if let function = before.first {
                let signature = try #require(symbols.functionSignature(for: function))
                #expect(signature.parameterTypes.first == context.kotlinCoroutineContextType)
                #expect(signature.typeParameterSymbols.count == 1)
                #expect(signature.typeParameterSymbols.allSatisfy { symbols.parentSymbol(for: $0) == function })
            }
            if pass == 0 {
                phase.registerCoroutineContextHierarchy(context: &context)
                phase.registerCoroutineContextElements(context: &context, isWasmTarget: false)
            }
            phase.registerCoroutineBuilderStubs(context: &context)
            #expect(symbols.lookupAll(fqName: withContextPath) == before)
            #expect(before.map { symbols.functionSignature(for: $0) } == signatures)
            let flowPath = context.flowPkg + [interner.intern("flow")]
            let flow = symbols.lookupAll(fqName: flowPath)
            try #require(flow.count == 1)
            let flowID = try #require(flow.first)
            #expect(symbols.externalLinkName(for: flowID) == "kk_flow_create")
            let afterIDs = symbols.allSymbols().map(\.id)
            phase.registerCoroutineBuilderStubs(context: &context)
            #expect(symbols.allSymbols().map(\.id) == afterIDs)
            #expect(symbols.lookupAll(fqName: flowPath) == flow)
            #expect(symbols.lookupAll(fqName: withContextPath) == before)
            #expect(before.map { symbols.functionSignature(for: $0) } == signatures)
            var ids: [SymbolID] = []
            for row in rows {
                let path = context.coroutinesPkg + [interner.intern(row.name)]
                let candidates = symbols.lookupAll(fqName: path).filter { symbols.symbol($0)?.kind == .function }
                try #require(candidates.count == row.parameterNames.count)
                for (candidate, names) in zip(candidates, row.parameterNames) {
                    let signature = try #require(symbols.functionSignature(for: candidate))
                    #expect(signature.receiverType == nil)
                    #expect(signature.valueParameterSymbols.compactMap {
                        symbols.symbol($0)?.name
                    }.map(interner.resolve) == names)
                    try #require(signature.parameterTypes.count == names.count)
                    let blockType = try #require(signature.parameterTypes.last)
                    guard case let .functionType(block) = types.kind(of: blockType) else {
                        Issue.record("Expected a suspend launcher block")
                        continue
                    }
                    #expect(block.receiver == scopeType)
                    #expect(block.params.isEmpty)
                    #expect(block.isSuspend)
                    #expect(block.nullability == .nonNull)
                    let expectedResult = row.name == "launch"
                        ? types.unitType
                        : (row.name == "withContext" ? signature.returnType : types.nullableAnyType)
                    #expect(block.returnType == expectedResult)
                    #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: names.count))
                    #expect(signature.valueParameterIsVararg == Array(repeating: false, count: names.count))
                    ids.append(candidate)
                }
            }
            let dispatcherPath = context.coroutinesPkg + [interner.intern("CoroutineDispatcher"), interner.intern("interceptContinuation")]
            let dispatcherMethods = symbols.lookupAll(fqName: dispatcherPath)
            try #require(dispatcherMethods.count == 1)
            let dispatcherMethod = dispatcherMethods[0]
            #expect(symbols.isSyntheticStubSymbol(dispatcherMethod))
            #expect(symbols.externalLinkName(for: dispatcherMethod) == "kk_continuation_interceptor_intercept_continuation")
            #expect(ids.count == (hasSourceWithContext ? 6 : 7))
            #expect(Set(ids).count == ids.count)
            if !previousIDs.isEmpty {
                #expect(ids == previousIDs)
            }
            previousIDs = ids
        }
    }
}
