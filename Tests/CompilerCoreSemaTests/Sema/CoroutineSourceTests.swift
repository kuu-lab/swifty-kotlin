@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineScopeSourceMigrationTests {
    @Test(arguments: [false, true], [false, true])
    func channelFactoryAndInterfaceKeepSeparateBinders(imported: Bool, hasNominal: Bool) throws {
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
        let path = context.channelsPkg + [interner.intern("Channel")]
        let binderName = interner.intern("E")
        let binderPath = path + [binderName]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.importedLibrary] : []
        let factory = symbols.define(
            kind: .function, name: interner.intern("Channel"), fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        )
        let factoryBinder = symbols.define(
            kind: .typeParameter, name: binderName, fqName: binderPath,
            declSite: imported ? nil : range, visibility: .private, flags: flags
        )
        symbols.setParentSymbol(factory, for: factoryBinder)
        let argument = types.make(.typeParam(TypeParamType(symbol: factoryBinder, nullability: .nonNull)))
        let signature = FunctionSignature(
            parameterTypes: [argument], returnType: argument, typeParameterSymbols: [factoryBinder]
        )
        symbols.setFunctionSignature(signature, for: factory)
        let declaredNominal: SymbolID?
        let declaredBinder: SymbolID?
        if hasNominal {
            let owner = symbols.define(
                kind: .interface, name: interner.intern("Channel"), fqName: path,
                declSite: imported ? nil : range, visibility: .public, flags: flags
            )
            let parameter = symbols.define(
                kind: .typeParameter, name: binderName,
                fqName: path + [interner.intern("$iface\(owner.rawValue)"), binderName],
                declSite: imported ? nil : range, visibility: .private, flags: flags
            )
            symbols.setParentSymbol(owner, for: parameter)
            types.setNominalTypeParameterSymbols([parameter], for: owner)
            types.setNominalTypeParameterVariances([.invariant], for: owner)
            declaredNominal = owner
            declaredBinder = parameter
        } else {
            declaredNominal = nil
            declaredBinder = nil
        }
        var previous: SymbolID?
        for _ in 0 ..< 2 {
            phase.registerCoreCoroutineTypes(context: &context)
            phase.registerCoroutineNominalTypes(context: &context)
            let owner = try #require(context.channelSymbol)
            let binder = try #require(types.nominalTypeParameterSymbols(for: owner).first)
            #expect(owner != factory && binder != factoryBinder)
            #expect(symbols.symbol(owner)?.kind == .interface)
            #expect(symbols.lookupNominal(fqName: path) == owner)
            #expect(symbols.lookupAll(fqName: binderPath) == [factoryBinder])
            #expect(types.nominalOwner(ofTypeParameter: binder) == owner)
            #expect(types.nominalOwner(ofTypeParameter: factoryBinder) != owner)
            #expect(symbols.parentSymbol(for: factoryBinder) == factory)
            #expect(symbols.parentSymbol(for: binder) == owner)
            #expect(symbols.functionSignature(for: factory) == signature)
            #expect(types.nominalTypeParameterVariances(for: owner) == [.invariant])
            if let declaredNominal, let declaredBinder {
                #expect(owner == declaredNominal && binder == declaredBinder)
            }
            let element = types.make(.typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
            #expect(context.channelType == types.make(.classType(ClassType(
                classSymbol: owner, args: [.invariant(element)], nullability: .nonNull
            ))))
            if let previous {
                #expect(binder == previous)
            }
            previous = binder
        }
    }

    @Test
    func bootstrapCoroutineNominalTypesPreserveInternedShapeAndOrder() throws {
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
        BundledSyntheticStubRegistration.bundledIndex = .empty
        BundledSyntheticStubRegistration.types = types
        BundledSyntheticStubRegistration.skippedCount = 0
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: .empty, projectsCoroutineContextIsActive: false
        )
        phase.registerCoroutinePackageTree(context: &context)
        phase.registerChannelAndFlowPackages(context: &context)
        var previousTypesInOrder: [TypeID] = []
        var previousBinders: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerCoreCoroutineTypes(context: &context)
            phase.registerCoroutineNominalTypes(context: &context)
            let rows: [(SymbolID?, TypeID?)] = [
                (context.kotlinCoroutineContextSymbol, context.kotlinCoroutineContextType),
                (context.continuationInterceptorSymbol, context.continuationInterceptorType),
                (context.throwableSymbol, context.throwableType),
                (context.exceptionSymbol, context.exceptionType),
                (context.coroutineScopeSymbol, context.coroutineScopeType),
                (context.jobSymbol, context.jobType),
                (context.dispatcherSymbol, context.dispatcherType),
                (context.coroutineStartSymbol, context.coroutineStartType),
                (context.channelIteratorSymbol, context.channelIteratorType),
                (context.cancellationSymbol, context.cancellationType),
            ]
            var ids: [TypeID] = []
            for row in rows {
                let symbol = try #require(row.0)
                let type = try #require(row.1)
                guard case let .classType(classType) = types.kind(of: type) else {
                    Issue.record("Expected bootstrap nominal type")
                    continue
                }
                #expect(classType.classSymbol == symbol)
                #expect(classType.args.isEmpty)
                #expect(classType.nullability == .nonNull)
                #expect(type == types.make(.classType(ClassType(
                    classSymbol: symbol, args: [], nullability: .nonNull
                ))))
                ids.append(type)
            }
            #expect(ids.count == rows.count)
            #expect(Set(ids).count == rows.count)
            #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
            if !previousTypesInOrder.isEmpty {
                #expect(ids == previousTypesInOrder)
            }
            previousTypesInOrder = ids
            let genericRows: [(path: [String], parameter: String, variance: TypeVariance, parented: Bool)] = [
                (["kotlin", "Result"], "T", .out, true),
                (["kotlin", "coroutines", "SuspendFunction"], "R", .out, true),
                (["kotlin", "coroutines", "Continuation"], "T", .in, true),
                (["kotlinx", "coroutines", "flow", "Flow"], "T", .out, false),
            ]
            var binders: [SymbolID] = []
            for row in genericRows {
                let path = row.path.map(interner.intern)
                let owner = try #require(symbols.lookup(fqName: path))
                let parameterPath = path + [interner.intern(row.parameter)]
                let candidates = symbols.lookupAll(fqName: parameterPath)
                try #require(candidates.count == 1)
                let binder = candidates[0]
                let symbol = try #require(symbols.symbol(binder))
                #expect(symbol.kind == .typeParameter)
                #expect(symbol.visibility == .private)
                #expect(symbol.flags == [])
                #expect(symbols.parentSymbol(for: binder) == (row.parented ? owner : nil))
                #expect(types.nominalTypeParameterSymbols(for: owner) == [binder])
                #expect(types.nominalTypeParameterVariances(for: owner) == [row.variance])
                binders.append(binder)
            }
            let factory = try #require(context.continuationFactoryTypeParamSymbol)
            #expect(!binders.contains(factory))
            #expect(symbols.symbol(factory)?.flags == [.synthetic])
            if !previousBinders.isEmpty {
                #expect(binders == previousBinders)
            }
            previousBinders = binders
        }
    }

    @Test
    func delayRequiresAVisibleDeclaration() throws {
        let ctx = try semaContext(
            from: #"suspend fun unresolved() { delay("text") }"#,
            expecting: [.error("KSWIFTK-SEMA-0023", containing: "delay")],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "ensureActive"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test
    func unrelatedImportDoesNotHideCoroutineSuspendBuilders() throws {
        TestStdlibCache.shared.prepare()
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.*
        import java.util.LinkedList

        suspend fun probe() {
            coroutineScope {
                supervisorScope {
                    withTimeout(1L) {
                        delay(1L)
                        async { 7 }.await()
                    }
                }
            }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.options.stdlibLibraryPath != nil)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func scopeBuildersAcceptReceiverFunctionValuesAndLiterals() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.*

        suspend fun throughCoroutine(block: suspend CoroutineScope.() -> Int): Int =
            coroutineScope(block = block)
        suspend fun throughSupervisor(block: suspend CoroutineScope.() -> Int): Int =
            supervisorScope(block)

        suspend fun probe(block: suspend CoroutineScope.() -> Int) {
            coroutineScope(block = block)
            supervisorScope(block)
            coroutineScope {
                val scope: CoroutineScope = this
                scope.ensureActive()
                async { 7 }.await()
            }
            supervisorScope {
                val scope: CoroutineScope = this
                scope.launch { }.join()
                coroutineContext.isActive
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let scopeSymbol = try #require(sema.symbols.lookupAll(
            fqName: ["kotlinx", "coroutines", "CoroutineScope"].map(ctx.interner.intern)
        ).first { sema.symbols.symbol($0)?.kind == .interface })
        for name in ["coroutineScope", "supervisorScope"] {
            let symbol = try #require(sema.symbols.lookupAll(
                fqName: ["kotlinx", "coroutines", name].map(ctx.interner.intern)
            ).first { sema.symbols.symbol($0)?.kind == .function })
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            let blockType = try #require(signature.parameterTypes.first)
            guard case let .functionType(block) = sema.types.kind(of: blockType) else {
                Issue.record("Expected a function-typed block")
                continue
            }
            let receiver = try #require(block.receiver)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected a CoroutineScope receiver")
                continue
            }
            #expect(receiverClass.classSymbol == scopeSymbol)
            #expect(block.isSuspend)
            #expect(block.params.isEmpty)
        }
    }

    @Test
    func scopeBuildersAreGenericOverBlockResult() throws {
        // KUU-4095: upstream declares `suspend fun <R> coroutineScope/
        // supervisorScope(block: suspend CoroutineScope.() -> R): R`; the
        // bundled declarations must match so explicit type arguments and the
        // block's result type flow through the signature.
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.*

        suspend fun probe() {
            val scopedIntExplicit: Int = coroutineScope<Int> { 5 }
            val supervisedIntExplicit: Int = supervisorScope<Int> { 6 }
            val scopedIntInferred = coroutineScope { 7 }
            val supervisedStrInferred = supervisorScope { "y" }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in ["coroutineScope", "supervisorScope"] {
            let symbol = try #require(sema.symbols.lookupAll(
                fqName: ["kotlinx", "coroutines", name].map(ctx.interner.intern)
            ).first { sema.symbols.symbol($0)?.kind == .function })
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.typeParameterSymbols.count == 1, "\(name) should declare one type parameter")
            guard case let .typeParam(returnParam) = sema.types.kind(of: signature.returnType) else {
                Issue.record("Expected \(name) to return its type parameter")
                continue
            }
            #expect(signature.typeParameterSymbols.contains(returnParam.symbol))
            let blockType = try #require(signature.parameterTypes.first)
            guard case let .functionType(block) = sema.types.kind(of: blockType),
                  case let .typeParam(blockReturn) = sema.types.kind(of: block.returnType) else {
                Issue.record("Expected \(name)'s block to return the type parameter")
                continue
            }
            #expect(blockReturn.symbol == returnParam.symbol)
        }
        // Explicit and inferred call results bind to the block's result type.
        let ast = try #require(ctx.ast)
        let probedNames: Set<String> = [
            "scopedIntExplicit", "supervisedIntExplicit",
            "scopedIntInferred", "supervisedStrInferred",
        ]
        var bound: [String: String] = [:]
        for index in ast.arena.exprs.indices {
            let expr = ExprID(rawValue: Int32(index))
            guard case let .localDecl(name, _, _, initializer, _, _, _) = ast.arena.expr(expr),
                  let initializer,
                  probedNames.contains(ctx.interner.resolve(name)),
                  let type = sema.bindings.exprType(for: initializer) else { continue }
            bound[ctx.interner.resolve(name)] = sema.types.renderType(type)
        }
        #expect(bound == [
            "scopedIntExplicit": "Int",
            "supervisedIntExplicit": "Int",
            "scopedIntInferred": "Int",
            "supervisedStrInferred": "String",
        ])
    }

    @Test
    func mismatchedExplicitScopeResultIsRejected() throws {
        // KUU-4095: a generic signature enforces the declared result instead
        // of silently coercing Any?.
        for statement in [
            "val x: Int = coroutineScope<Int> { \"nope\" }",
            "val x: Int = supervisorScope<Int> { \"nope\" }",
            "val x: String = coroutineScope { 5 }",
        ] {
            let ctx = try semaContext(from: """
            import kotlinx.coroutines.*

            suspend fun probe() {
                \(statement)
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(ctx.diagnostics.hasError, "Expected rejection of `\(statement)`")
        }
    }

    @Test
    func receiverlessCoroutineIsActiveIsNotInvented() throws {
        let ctx = try semaContext(from: """
            import kotlinx.coroutines.*
            fun outside(): Boolean = isActive
            fun CoroutineScope.inside(): Boolean = isActive
            fun local(): Boolean { val isActive = true; return isActive }
            """, expecting: [.error("KSWIFTK-SEMA-0022", containing: "isActive")],
            includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let path = try #require(ctx.options.inputs.first)
        let references = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            guard case let .nameRef(name, _) = expression else { return false }
            return name == ctx.interner.intern("isActive")
        }
        #expect(references.count == 3)
        let outside = try #require(references.first)
        #expect(sema.bindings.exprType(for: outside) == sema.types.errorType)
        #expect(ctx.errorDiagnostics.count == 1)
        #expect(ctx.errorDiagnostics.contains { $0.message.contains("isActive") })
        #expect(sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "isActive"].map(ctx.interner.intern)).isEmpty)
        let scopeProperty = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "CoroutineScope", "isActive"].map(ctx.interner.intern)))
        #expect(references.dropFirst().contains { sema.bindings.identifierSymbol(for: $0) == scopeProperty })
        #expect(references.dropFirst().allSatisfy { sema.bindings.exprType(for: $0) == sema.types.booleanType })
    }

    @Test
    func factoriesAndHelpersUseBundledDeclarations() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.CoroutineContext
        import kotlin.coroutines.EmptyCoroutineContext
        import kotlinx.coroutines.*

        fun CoroutineScope.implicitEnsureActive() { ensureActive() }
        fun CoroutineScope.implicitIsActive(): Boolean = isActive
        fun CoroutineContext.implicitIsActive(): Boolean = isActive
        fun outsideScopeIsActive(): Boolean = isActive

        suspend fun probe() {
            val job: CompletableJob = Job()
            SupervisorJob(job)
            job.complete()
            val scope = CoroutineScope(EmptyCoroutineContext)
            scope.ensureActive()
            scope.cancel()
            scope.coroutineContext.ensureActive()
            scope.coroutineContext.cancel()
            currentCoroutineContext()
            MainScope().cancel()
            println(GlobalScope.isActive)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0022", containing: "isActive")], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 1)
        let sema = try #require(ctx.sema)
        let package = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: ["kotlin", "coroutines", "CoroutineContext", "cancel"].map(ctx.interner.intern)).isEmpty)

        for name in ["Job", "SupervisorJob", "CoroutineScope", "MainScope", "currentCoroutineContext"] {
            let symbol = try #require(sema.symbols.lookupAll(fqName: package + [ctx.interner.intern(name)]).first {
                sema.symbols.symbol($0)?.kind == .function
            })
            #expect(sema.symbols.isSourceBackedSymbol(symbol), "\(name) should be source backed")
            #expect(sema.symbols.externalLinkName(for: symbol) == nil)
        }

        let ensureActive = package + [ctx.interner.intern("ensureActive")]
        let receiverFunctions = sema.symbols.lookupAll(fqName: ensureActive).filter {
            sema.symbols.symbol($0)?.kind == .function
        }
        #expect(receiverFunctions.count == 3)
        for function in receiverFunctions {
            #expect(sema.symbols.isSourceBackedSymbol(function))
            #expect(sema.symbols.functionSignature(for: function)?.receiverType != nil)
        }
        let ast = try #require(ctx.ast)
        let implicitCall = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == ctx.interner.intern("ensureActive")
        })
        let callee = try #require(sema.bindings.callBinding(for: implicitCall)?.chosenCallee)
        let scopeType = try #require(sema.symbols.lookupAll(fqName: package + [ctx.interner.intern("CoroutineScope")]).first {
            sema.symbols.symbol($0)?.kind == .interface
        })
        let receiver = try #require(sema.symbols.functionSignature(for: callee)?.receiverType)
        guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
            Issue.record("implicit ensureActive must use a source scope receiver")
            return
        }
        #expect(receiverClass.classSymbol == scopeType)
        #expect(sema.symbols.isSourceBackedSymbol(callee))
        #expect(sema.symbols.externalLinkName(for: callee) == nil)

        let activeProperties = sema.symbols.lookupAll(fqName: package + [ctx.interner.intern("isActive")])
        #expect(activeProperties.count == 2)
        #expect(Set(activeProperties.compactMap { sema.symbols.extensionPropertyReceiverType(for: $0) }).count == 2)
        for property in activeProperties {
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.extensionPropertyGetterAccessor(for: property) != nil)
            #expect(sema.symbols.externalLinkName(for: property) == nil)
        }
        let implicitReads = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .nameRef(name, _) = expression else { return false }
            return name == ctx.interner.intern("isActive")
        }
        #expect(implicitReads.count == 3)
        #expect(Set(implicitReads.compactMap { sema.bindings.identifierSymbol(for: $0) }) == Set(activeProperties))
        #expect(implicitReads.filter { sema.bindings.exprType(for: $0) == sema.types.errorType }.count == 1)
    }

    @Test
    func ambientEnsureActiveSourceBridgePreservesThrowChannel() throws {
        let ctx = makeContextFromSource("""
        @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
        package kotlinx.coroutines.flow
        import kotlinx.coroutines.__kkEnsureActive

        suspend fun probe(): Int = try {
            __kkEnsureActive()
            1
        } catch (failure: Throwable) {
            2
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let scope = try #require(sources.first { $0.path == "__bundled_kotlinx/coroutines/CoroutineScope.kt" })
        let text = String(decoding: scope.contents, as: UTF8.self)
        let bridgeText = """
        @KsSymbolName("kk_ensure_active")
        internal external fun __kkEnsureActive()
        """
        let range = try #require(text.range(of: bridgeText))
        // Use the exact source declaration slice with its package/import, not
        // a redeclaration of the rest of CoroutineScope's dependency graph.
        let slice = "package kotlinx.coroutines\nimport kotlin.internal.KsSymbolName\n" + String(text[range])
        _ = ctx.sourceManager.addFile(path: scope.path, contents: Data(slice.utf8), origin: .bundledStdlib)
        let annotations = try #require(sources.first { $0.path == "__bundled_kotlin/internal/Annotations.kt" })
        _ = ctx.sourceManager.addFile(path: annotations.path, contents: annotations.contents, origin: .bundledStdlib)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let bridge = try #require(ctx.symbol("kotlinx.coroutines.__kkEnsureActive"))
        #expect(sema.symbols.isSourceBackedSymbol(bridge))
        #expect(sema.symbols.symbol(bridge)?.visibility == .internal)
        #expect(sema.symbols.externalLinkName(for: bridge) == "kk_ensure_active")
        #expect(sema.symbols.lookupAll(fqName: ["kotlinx", "coroutines", "ensureActive"].map(ctx.interner.intern)).isEmpty)

        let module = try #require(ctx.kir)
        var calls = 0
        for declaration in module.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            for instruction in function.body {
                guard case let .call(symbol, callee, arguments, _, canThrow, thrownResult, _, _) = instruction,
                      ctx.interner.resolve(callee) == "kk_ensure_active"
                else { continue }
                #expect(symbol == bridge)
                #expect(arguments.isEmpty)
                #expect(canThrow)
                let thrownSlot = try #require(thrownResult)
                #expect(function.body.contains {
                    if case let .jumpIfNotNull(value, _) = $0 { return value == thrownSlot }
                    return false
                })
                calls += 1
            }
        }
        #expect(calls == 1)
    }

    @Test
    func extensionPropertiesWithDifferentReceiversKeepSeparateSymbols() throws {
        let ctx = try semaContext(from: """
        package sample
        class First
        class Second
        val First.active: Boolean get() = true
        val Second.active: Boolean get() = false
        fun probe(first: First, second: Second) {
            println(first.active)
            println(second.active)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let properties = sema.symbols.lookupAll(fqName: ["sample", "active"].map(ctx.interner.intern))
        #expect(properties.count == 2)
        #expect(Set(properties.compactMap { sema.symbols.extensionPropertyReceiverType(for: $0) }).count == 2)
    }
}

@Suite
struct CoroutineNominalSourceTests {
    @Test
    func explicitStartResolvesWithoutBundledStdlib() throws {
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.*
        fun startJob(job: Job): Boolean = job.start()
        fun startDeferred(deferred: Deferred): Boolean = deferred.start()
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let start = try #require(ctx.symbol("kotlinx.coroutines.Job.start"))
        #expect(sema.symbols.symbol(start)?.flags.contains(.synthetic) == true)
    }

    @Test
    func nominalHierarchyAndConstructorsResolveFromBundledSource() throws {
        // Keep the qualified super-call regression independent of JobImpl's body.
        let source = """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*
        import kotlinx.coroutines.internal.ScopeCoroutine

        class JobSupportProbe : JobSupport(true), CompletableJob {
            override fun complete(value: Any): Boolean = super<JobSupport>.complete(value)
            override fun complete(): Boolean = complete(Unit)
            override fun completeExceptionally(exception: Throwable): Boolean =
                super<JobSupport>.completeExceptionally(exception)
        }

        fun job(parent: Job?): CompletableJob = JobImpl(parent)
        fun child(job: JobSupport): ChildJob = job
        fun parent(job: JobSupport): ParentJob = job
        fun context(job: JobSupport): CoroutineContext.Element = job
        fun continuation(coroutine: AbstractCoroutine<String>): Continuation<String> = coroutine
        fun scope(coroutine: AbstractCoroutine<String>): CoroutineScope = coroutine
        fun contravariant(coroutine: AbstractCoroutine<Any>): AbstractCoroutine<String> = coroutine
        fun scoped(context: CoroutineContext, continuation: Continuation<String>): AbstractCoroutine<String> =
            ScopedCoroutine<String>(context, continuation)
        fun canonical(context: CoroutineContext, continuation: Continuation<String>): AbstractCoroutine<String> =
            ScopeCoroutine<String>(context, continuation)
        fun dispatched(context: CoroutineContext, continuation: Continuation<String>): ScopedCoroutine<String> =
            DispatchedCoroutine<String>(context, continuation)
        fun immediate(dispatcher: MainCoroutineDispatcher): CoroutineDispatcher = dispatcher.immediate
        fun handle(): ChildHandle = NonDisposableHandle
        fun disposable(): DisposableHandle = NonDisposableHandle
        fun task(task: DispatchedTask<String>): Continuation<String> = task.delegate
        fun complete(job: CompletableJob): Boolean = job.complete()
        fun completeDeferred(deferred: CompletableDeferred<Int>): Boolean = deferred.complete(42)
        fun compatibility(job: JobSupport): Boolean = job.complete(42)
        fun failJob(job: CompletableJob, failure: Throwable): Boolean = job.completeExceptionally(failure)
        fun failDeferred(job: CompletableDeferred<Int>, failure: Throwable): Boolean = job.completeExceptionally(failure)
        fun failSupport(job: JobSupport, failure: Any?): Boolean = job.completeExceptionally(failure)
        fun badFailJob(job: Job, failure: Throwable): Boolean = job.completeExceptionally(failure)
        fun badFailNull(job: CompletableJob): Boolean = job.completeExceptionally(null)
        fun badFailType(job: CompletableDeferred<Int>): Boolean = job.completeExceptionally("wrong")
        fun badJob(job: Job): Boolean = job.complete(42)
        fun badDeferred(deferred: CompletableDeferred<Int>): Boolean = deferred.complete("wrong")
        fun factory(): CompletableJob = Job()
        fun supervisor(): CompletableJob = SupervisorJob()
        fun deferredJob(deferred: Deferred): Job = deferred
        fun startJob(job: Job): Boolean = job.start()
        fun startDeferred(deferred: Deferred<Int>): Boolean = deferred.start()
        fun startCompletable(job: CompletableJob): Boolean = job.start()
        fun startCompletableDeferred(deferred: CompletableDeferred<Int>): Boolean = deferred.start()
        fun startSupport(job: JobSupport): Boolean = job.start()
        fun producerScope(scope: kotlinx.coroutines.channels.ProducerScope<Int>): CoroutineContext = scope.coroutineContext
        fun actorScope(scope: kotlinx.coroutines.channels.ActorScope<Int>): CoroutineContext = scope.coroutineContext
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        let badLines = Set(source.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
            line.contains("fun badJob(") || line.contains("fun badDeferred(") || line.contains("fun badFail") ? index + 1 : nil
        })
        #expect(errors.count == badLines.count, "\(errors)")
        #expect(Set(errors.compactMap { diagnostic in
            diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        }) == badLines, "\(errors)")
        let sema = try #require(ctx.sema)
        let root = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let expected: [(String, SymbolKind)] = [
            ("Job", .interface), ("CoroutineScope", .interface),
            ("ChildJob", .interface), ("ParentJob", .interface),
            ("ChildHandle", .interface), ("CompletableJob", .interface),
            ("JobSupport", .class), ("JobImpl", .class),
            ("AbstractCoroutine", .class), ("ScopedCoroutine", .class),
            ("DispatchedCoroutine", .class), ("DispatchedTask", .class),
            ("CoroutineDispatcher", .class), ("MainCoroutineDispatcher", .class),
            ("NonDisposableHandle", .object),
        ]
        for (name, kind) in expected {
            let nominals = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern(name)]).filter {
                sema.symbols.symbol($0)?.kind == kind
            }
            #expect(nominals.count == 1, "\(name) must have exactly one nominal declaration")
            let symbol = try #require(nominals.first)
            let info = try #require(sema.symbols.symbol(symbol))
            #expect(!info.flags.contains(.synthetic), "\(name) must be source-backed")
            #expect(sema.symbols.sourceFileID(for: symbol) != nil)
        }
        let abstractCoroutine = try #require(sema.symbols.lookup(
            fqName: root + [ctx.interner.intern("AbstractCoroutine")]
        ))
        #expect(sema.types.nominalTypeParameterVariances(for: abstractCoroutine) == [.in])
        let jobSupport = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern("JobSupport")]))
        #expect(sema.symbols.symbol(jobSupport)?.flags.contains(.abstractType) == true)
        let ast = try #require(ctx.ast)
        let completeName = ctx.interner.intern("complete")
        #expect(sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job"), completeName]).isEmpty)
        let deferredMember = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern("CompletableDeferred"), completeName]))
        let completeMember = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern("CompletableJob"), completeName]))
        let supportHelper = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern("JobSupport"), completeName]))
        #expect(sema.symbols.symbol(supportHelper)?.visibility == .public)
        let supportOverride = try #require(sema.symbols.lookupAll(fqName: ["JobSupportProbe", "complete"].map(ctx.interner.intern)).first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
        })
        #expect(sema.symbols.externalLinkName(for: supportHelper) == "kk_job_complete")
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _): return name == completeName
            case let .call(callee, _, _, _):
                guard case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
                return name == completeName
            default: return false
            }
        }
        let validCalls = Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        #expect(validCalls == [deferredMember, completeMember, supportHelper, supportOverride])
        let exceptionalName = ctx.interner.intern("completeExceptionally")
        let jobOwner = try #require(sema.symbols.lookupNominal(fqName: root + [ctx.interner.intern("Job")]))
        let hiddenCompletions = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job"), exceptionalName])
        #expect(hiddenCompletions.count == 1)
        let hiddenCompletion = try #require(hiddenCompletions.first)
        #expect(isHiddenByDeprecationOrVersionAnnotation(hiddenCompletion, symbols: sema.symbols))
        #expect(sema.symbols.isSourceBackedSymbol(hiddenCompletion))
        #expect(sema.symbols.externalLinkName(for: hiddenCompletion) == "kk_job_complete_exceptionally")
        let jobLayout = try #require(sema.symbols.nominalLayout(for: jobOwner))
        // Historical published Job metadata reserves this slot; later
        // methods and getter slots must not move when the API is hidden.
        #expect(jobLayout.vtableSize == 13)
        #expect(jobLayout.vtableSlots[hiddenCompletion] == 9)
        let attach = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern("Job"), ctx.interner.intern("attachChild")]))
        #expect(jobLayout.vtableSlots[attach] == 10)
        let completionHandlers = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job"), ctx.interner.intern("invokeOnCompletion")])
        #expect(completionHandlers.count == 2)
        for candidate in completionHandlers {
            let arity = try #require(sema.symbols.functionSignature(for: candidate)?.parameterTypes.count)
            #expect(jobLayout.vtableSlots[candidate] == (arity == 1 ? 11 : 12))
        }
        let exceptionalMembers = try ["CompletableJob", "CompletableDeferred", "JobSupport"].map { owner in
            try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern(owner), exceptionalName]))
        }
        let supportExceptional = exceptionalMembers[2]
        #expect(sema.symbols.externalLinkName(for: supportExceptional) == "kk_job_complete_exceptionally")
        #expect(sema.symbols.symbol(supportExceptional)?.visibility == .public)
        #expect(!isHiddenByDeprecationOrVersionAnnotation(supportExceptional, symbols: sema.symbols))
        #expect(sema.symbols.nominalLayout(for: jobSupport)?.vtableSlots[supportExceptional] == 11)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false,
            includeSyntheticNominalAnchors: true, includePrecomputedStdlibSynthesis: true
        ).filter {
            $0.fqName == "kotlinx.coroutines.Job" || $0.fqName == "kotlinx.coroutines.JobSupport"
                || $0.fqName.hasSuffix(".completeExceptionally")
        }
        let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
        let jobRecords = decoded.filter { $0.fqName == "kotlinx.coroutines.Job" && $0.kind == .interface }
        #expect(jobRecords.count == 1)
        let jobRecord = try #require(jobRecords.first)
        #expect(jobRecord.declaredVtableSize == 13)
        #expect(jobRecord.vtableSlots?.contains("kotlinx.coroutines.Job.completeExceptionally#1#0#") == true)
        let hiddenRecords = decoded.filter { $0.fqName == "kotlinx.coroutines.Job.completeExceptionally" }
        #expect(hiddenRecords.count == 1)
        let hiddenRecord = try #require(hiddenRecords.first)
        #expect(hiddenRecord.externalLinkName == "kk_job_complete_exceptionally")
        #expect(hiddenRecord.annotations.contains {
            $0.annotationFQName == "kotlin.Deprecated" && $0.arguments.contains { $0.contains("HIDDEN") }
        })
        let supportRecord = try #require(decoded.first { $0.fqName == "kotlinx.coroutines.JobSupport" && $0.kind == .class })
        #expect(supportRecord.declaredVtableSize == 19)
        #expect(supportRecord.vtableSlots?.contains("kotlinx.coroutines.JobSupport.completeExceptionally#1#0#") == true)
        let exceptionalCalls = memberCallExprIDs(named: "completeExceptionally", in: ast, interner: ctx.interner).filter { call in
            guard let range = ast.arena.exprRange(call) else { return false }
            return ctx.options.inputs.contains(ctx.sourceManager.path(of: range.start.file))
                && !badLines.contains(ctx.sourceManager.lineColumn(of: range.start).line)
        }
        #expect(Set(exceptionalCalls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == Set(exceptionalMembers))
        let jobSupportCalls = memberCallExprIDs(named: "completeExceptionally", in: ast, interner: ctx.interner).filter { call in
            guard let range = ast.arena.exprRange(call),
                  ctx.options.inputs.contains(ctx.sourceManager.path(of: range.start.file)),
                  case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(call),
                  case let .superRef(qualifier?, _, _) = ast.arena.expr(receiver)
            else { return false }
            return ctx.interner.resolve(qualifier) == "JobSupport"
        }
        #expect(jobSupportCalls.count == 1)
        for call in jobSupportCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == jobSupport)
        }
        for name in ["Job", "ChildJob", "ParentJob"] {
            let parent = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern(name)]))
            #expect(sema.symbols.directSupertypes(for: jobSupport).contains(parent))
        }
        let job = try #require(sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job")]).first {
            sema.symbols.symbol($0)?.kind == .interface
        })
        let active = try #require(sema.symbols.lookup(fqName: root + [ctx.interner.intern("Job"), ctx.interner.intern("isActive")]))
        #expect(sema.symbols.parentSymbol(for: active) == job)
        let starts = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job"), ctx.interner.intern("start")])
        #expect(starts.count == 1)
        let start = try #require(starts.first)
        #expect(sema.symbols.parentSymbol(for: start) == job)
        let signature = try #require(sema.symbols.functionSignature(for: start))
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.returnType == sema.types.booleanType)
        #expect(!signature.isSuspend)
        #expect(sema.symbols.sourceFileID(for: start) != nil)
    }
}

@Suite
struct CoroutineNameSourceTests {
    @Test
    func coroutineNameRequiresAVisibleDeclaration() throws {
        let ctx = try semaContext(
            from: "fun marker(): Int = 1",
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "CoroutineName"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: name).isEmpty)
        #expect(ctx.symbol("kotlin.coroutines.CoroutineContext") != nil)
    }

    @Test
    func indexedArgumentsUseCompanionTypesForUserDefinedKeys() throws {
        let ctx = try semaContext(from: """
        interface Key<E>
        class Item {
            companion object : Key<Item>
        }
        class Table {
            operator fun <E> get(key: Key<E>): E? = null
        }
        fun lookup(table: Table): Item? = table[Item]
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nameElementAndCompanionKeyResolveFromBundledSource() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.CoroutineName

        fun lookup(ctx: CoroutineContext): CoroutineName? = ctx[CoroutineName]
        fun explicit(ctx: CoroutineContext): CoroutineName? = ctx[CoroutineName.Key]
        fun get(ctx: CoroutineContext): CoroutineName? = ctx.get(CoroutineName)
        fun element(name: CoroutineName): CoroutineContext.Element = name
        fun key(): CoroutineContext.Key<CoroutineName> = CoroutineName
        fun name(element: CoroutineName): String = element.name
        fun elementKey(element: CoroutineName): CoroutineContext.Key<*> = element.key
        fun create(): CoroutineName = CoroutineName(name = "worker")
        fun compose(left: CoroutineName, right: CoroutineContext): CoroutineContext = left + right
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "CoroutineName"].map(ctx.interner.intern)
        let nominals = sema.symbols.lookupAll(fqName: fqName).filter {
            sema.symbols.symbol($0)?.kind == .class
        }
        #expect(nominals.count == 1)
        let nameSymbol = try #require(nominals.first)
        #expect(sema.symbols.isSourceBackedSymbol(nameSymbol))
        #expect(sema.symbols.symbol(nameSymbol)?.declSite != nil)
        #expect(sema.symbols.lookupAll(fqName: fqName).allSatisfy {
            sema.symbols.symbol($0)?.kind != .function
        })
        let elementSymbol = try #require(ctx.symbol("kotlin.coroutines.CoroutineContext.Element"))
        #expect(sema.symbols.directSupertypes(for: nameSymbol).contains(elementSymbol))
        #expect(sema.symbols.nominalLayout(for: elementSymbol)?.vtableSize == 3)
        let companion = try #require(sema.symbols.companionObjectSymbol(for: nameSymbol))
        #expect(sema.symbols.symbol(companion)?.name == ctx.interner.intern("Key"))
        #expect(sema.symbols.isSourceBackedSymbol(companion))
        #expect(sema.symbols.externalLinkName(for: companion) == runtimeABIName(.coroutineNameKey))
        let records = MetadataEncoder().buildRecords(
            symbols: sema.symbols,
            types: sema.types,
            moduleName: "KSwiftKStdlib",
            interner: ctx.interner,
            functionLinkNames: [:]
        )
        let keyRecord = try #require(records.first {
            $0.fqName == "kotlinx.coroutines.CoroutineName.Key"
        })
        #expect(keyRecord.externalLinkName == runtimeABIName(.coroutineNameKey))
        let encoder = MetadataEncoder()
        for encoded in [Data(encoder.serialize(records).utf8), encoder.serializeCompactIndexed(records)] {
            let decoded = MetadataDecoder().decode(encoded)
            #expect(decoded.first { $0.fqName == keyRecord.fqName }?.externalLinkName == runtimeABIName(.coroutineNameKey))
            #expect(decoded.first { $0.fqName == "kotlinx.coroutines.CoroutineName.name" }?.externalLinkName == runtimeABIName(.coroutineNameGet))
        }
        for (member, link) in [("name", runtimeABIName(.coroutineNameGet)), ("key", runtimeABIName(.coroutineNameKeyGet))] {
            let property = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(member)]))
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.externalLinkName(for: property) == link)
            let propertyRecord = MetadataEncoder().buildRecord(
                for: try #require(sema.symbols.symbol(property)),
                symbols: sema.symbols,
                types: sema.types,
                moduleName: "KSwiftKStdlib",
                interner: ctx.interner,
                functionLinkNames: [SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property): "get"]
            )
            #expect(propertyRecord.externalLinkName == link)
            #expect(propertyRecord.propertyGetterExternalLinkName == link)
        }
    }
}


@Suite
struct CoroutineContextCancelDeclarationTests {
    @Test
    func bareContextDoesNotInventCancellationMembers() throws {
        for imports in ["", "import kotlin.coroutines.cancellation.cancel"] {
            let ctx = makeContextFromSource("""
            import kotlin.coroutines.CoroutineContext
            \(imports)
            fun ordinary(ctx: CoroutineContext) { ctx.cancel() }
            fun safe(ctx: CoroutineContext?) { ctx?.cancel() }
            """, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            let owner = ["kotlin", "coroutines", "CoroutineContext", "cancel"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: owner).isEmpty)
            let package = ["kotlin", "coroutines", "cancellation", "cancel"].map(ctx.interner.intern)
            #expect(!sema.symbols.lookupAll(fqName: package).contains {
                sema.symbols.functionSignature(for: $0)?.receiverType != nil
            })
        }
    }

    @Test
    func declaredContextExtensionOwnsOrdinaryAndSafeCalls() throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.CoroutineContext
        fun CoroutineContext.cancel(): String = "custom"
        fun CoroutineContext.cancel(reason: String): String = reason
        fun ordinary(ctx: CoroutineContext): String = ctx.cancel()
        fun safe(ctx: CoroutineContext?): String? = ctx?.cancel()
        fun safeWithArgument(ctx: CoroutineContext?): String? = ctx?.cancel("reason")
        """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let extensions = sema.symbols.lookupAll(fqName: [ctx.interner.intern("cancel")])
        let zero = try #require(extensions.first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
        })
        let one = try #require(extensions.first {
            sema.symbols.functionSignature(for: $0)?.parameterTypes.count == 1
        })
        for (name, selected) in [("ordinary", zero), ("safe", zero), ("safeWithArgument", one)] {
            let function = try findKIRFunction(named: name, in: kir, interner: ctx.interner)
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == selected
            })
        }
    }

    @Test
    func bundledContextCancellationUsesItsDeclaredExtension() throws {
        let ctx = try kirContext(from: """
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.CancellationException
        import kotlinx.coroutines.cancel
        fun standard(ctx: CoroutineContext) { ctx.cancel() }
        fun explicitCause(ctx: CoroutineContext, cause: CancellationException) { ctx.cancel(cause) }
        fun nullable(ctx: CoroutineContext?) { ctx?.cancel() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let package = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let selected = try #require(sema.symbols.lookupAll(fqName: package + [ctx.interner.intern("cancel")]).first {
            guard let receiver = sema.symbols.functionSignature(for: $0)?.receiverType,
                  case let .classType(type) = sema.types.kind(of: receiver),
                  let owner = sema.symbols.symbol(type.classSymbol) else { return false }
            return owner.fqName == ["kotlin", "coroutines", "CoroutineContext"].map(ctx.interner.intern)
        })
        #expect(sema.symbols.isSourceBackedSymbol(selected))
        let signature = try #require(sema.symbols.functionSignature(for: selected))
        #expect(signature.valueParameterHasDefaultValues == [true])
        let bindings = sema.bindings.callBindings.filter { isUserSourceExpr($0.key, in: ctx) }
        #expect(bindings.count == 3)
        #expect(bindings.allSatisfy { $0.value.chosenCallee == selected })

        let explicit = try findKIRFunction(named: "explicitCause", in: kir, interner: ctx.interner)
        #expect(explicit.body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == selected
        })
    }

}
