@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation
import RuntimeABI

@Suite
struct LockNominalSourceOwnershipTests {
    @Test func bareModeDoesNotInventLock() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.lookupNominal(fqName: ["kotlin", "concurrent", "Lock"].map(ctx.interner.intern)) == nil)
    }

    @Test func declaredHandleOwnsTheExistingGenericWithLockSurface() throws {
        let ctx = makeContextFromSource("""
        import kotlin.concurrent.Lock
        import kotlin.concurrent.withLock

        fun integer(lock: Lock): Int = lock.withLock { 7 }
        fun text(lock: Lock): String = lock.withLock { "ok" }
        fun generic(lock: Lock, action: () -> String): String = lock.withLock(action)
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["concurrent/LockHandle.kt", "concurrent/Lock.kt", "internal/Annotations.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "concurrent"].map(ctx.interner.intern)
        let owner = pkg + [ctx.interner.intern("Lock")]
        let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
        #expect(sema.symbols.symbol(nominal)?.kind == .class)
        #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
        let constructors = sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern("<init>")])
        #expect(constructors.count == 1)
        #expect(constructors.allSatisfy { sema.symbols.symbol($0)?.visibility == .private })
        let withLock = try #require(sema.symbols.lookup(fqName: pkg + [ctx.interner.intern("withLock")]))
        #expect(!sema.symbols.isSyntheticStubSymbol(withLock))
        let bridge = try #require(sema.symbols.lookup(fqName: pkg + [ctx.interner.intern("__kkLockWithLock")]))
        #expect(sema.symbols.externalLinkName(for: bridge) == "__kk_lock_withLock")
    }
}

@Suite
struct MutexSourceOwnershipTests {
    @Test(arguments: ["imported-default", "imported-required", "authored", "bare"])
    func importedDefaultOwnerSuppressesOnlyRedundantZeroArgumentMutexRows(mode: String) throws {
        let ctx = makeCompilationContext(inputs: [], emit: .jvmJar, includeStdlib: false)
        let interner = ctx.interner
        let owner = ["kotlinx", "coroutines", "sync", "Mutex"].map(interner.intern)
        let index: BundledDeclarationIndex
        if mode == "bare" {
            index = .empty
        } else {
            let declarations = mode == "authored" ? """
                suspend fun lock()
                suspend fun lock(owner: Any?)
                fun unlock()
                fun unlock(owner: Any?)
                """ : """
                suspend fun lock(owner: Any?\(mode == "imported-default" ? " = null" : ""))
                fun unlock(owner: Any?\(mode == "imported-default" ? " = null" : ""))
                """
            let source = """
                package kotlinx.coroutines.sync
                interface Mutex {
                    \(declarations)
                }
                """
            if mode == "authored" {
                _ = ctx.sourceManager.addFile(path: "Mutex.kt", contents: Data(source.utf8), origin: .bundledStdlib)
            } else {
                try #require(ctx.sourceManager.addGeneratedJVMDeclaration(
                    path: "Mutex.kt", contents: Data(source.utf8), provenance: .importedClassfile
                ) != nil)
            }
            try LexPhase().run(ctx)
            try ParsePhase().run(ctx)
            try BuildASTPhase().run(ctx)
            try #require(!ctx.diagnostics.hasError)
            let ast = try #require(ctx.ast)
            index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: interner)
            for name in ["lock", "unlock"].map(interner.intern) {
                #expect(index.contains(ownerFQName: owner, name: name, arity: 1))
                #expect(index.contains(ownerFQName: owner, name: name, arity: 0) == (mode == "authored"))
                #expect(index.containsImportedDefaultedMember(ownerFQName: owner, name: name, arity: 0)
                    == (mode == "imported-default"))
            }
        }
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: index, projectsCoroutineContextIsActive: false
        )
        phase.registerCoroutinePackageTree(context: &context)
        for _ in 0 ..< 2 {
            phase.registerCoroutineSyncStubs(context: &context)
            for name in ["lock", "unlock"] {
                let members = symbols.lookupAll(fqName: owner + [interner.intern(name)])
                let signatures = members.compactMap { symbols.functionSignature(for: $0) }
                let expected = mode == "bare" ? [0, 1] : mode == "imported-required" ? [0] : []
                #expect(signatures.map { $0.parameterTypes.count }.sorted() == expected)
                #expect(signatures.allSatisfy { $0.isSuspend == (name == "lock") })
                if let zero = members.first(where: { symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true }) {
                    #expect(symbols.externalLinkName(for: zero) == "kk_mutex_\(name)")
                }
            }
            let semaphore = ["kotlinx", "coroutines", "sync", "Semaphore"].map(interner.intern)
            for name in ["acquire", "release"] {
                let rows = symbols.lookupAll(fqName: semaphore + [interner.intern(name)])
                #expect(rows.count == 1)
                let row = try #require(rows.first)
                #expect(symbols.externalLinkName(for: row) == "kk_semaphore_\(name)")
            }
        }
    }

    @Test
    func userSynchronizationDeclarationsAreNotSynthetic() throws {
        let ctx = makeContextFromSource("""
        package kotlinx.coroutines.sync
        interface Mutex { fun lock(): String }
        interface Semaphore { fun acquire(): Int }
        fun readMutex(mutex: Mutex): String = mutex.lock()
        fun takePermit(semaphore: Semaphore): Int = semaphore.acquire()
        """, includeStdlib: false)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let package = ["kotlinx", "coroutines", "sync"].map(ctx.interner.intern)
        for (type, member, caller) in [("Mutex", "lock", "readMutex"), ("Semaphore", "acquire", "takePermit")] {
            let owner = package + [ctx.interner.intern(type)]
            let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
            #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            let method = try #require(sema.symbols.lookup(fqName: owner + [ctx.interner.intern(member)]))
            #expect(!sema.symbols.isSyntheticStubSymbol(method))
            #expect(sema.symbols.externalLinkName(for: method) == nil)
            let function = try findKIRFunction(named: caller, in: kir, interner: ctx.interner)
            #expect(function.body.contains { instruction in
                guard case let .virtualCall(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == method
            })
        }
    }

    @Test(arguments: StdlibProfile.allCases)
    func sourceMutexRetainsTheOwnerSuspendAndThrowContracts(profile: StdlibProfile) throws {
        let user = "mutex-user.kt"
        let source = """
        import kotlinx.coroutines.sync.Mutex
        suspend fun handoff(mutex: Mutex, owner: Any) {
            mutex.lock()
            mutex.unlock()
            mutex.lock(owner = owner)
            mutex.unlock(owner = owner)
        }
        """
        let path = "__bundled_native/Mutex.kt"
        let declaration = try BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == path
        }
        #expect((declaration != nil) == (profile == .full))
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path == path
        })
        let routes: [(target: TargetTriple, bundled: Bool)] = [
            (.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, true),
        ]
        for route in routes {
            let manager = SourceManager()
            _ = manager.addFile(path: user, contents: Data(source.utf8))
            let resource = route.bundled && !route.target.isWasm ? declaration : nil
            if let resource {
                _ = manager.addFile(path: resource.path, contents: resource.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "MutexSourceOwnership", inputs: [user], outputPath: "unused.kir",
                    emit: .kirDump, target: route.target, includeStdlib: false,
                    allowDefaultStdlibLibrary: false, stdlibProfile: profile
                ),
                sourceManager: manager,
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            if profile == .minimal {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-LIB-0036" && $0.message.contains("kotlinx.coroutines.sync.Mutex")
                })
                continue
            }
            if resource == nil && !route.target.isWasm {
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError)
                let sema = try #require(ctx.sema)
                let owner = ["kotlinx", "coroutines", "sync", "Mutex"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupNominal(fqName: owner) == nil)
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let owner = ["kotlinx", "coroutines", "sync", "Mutex"].map(ctx.interner.intern)
            let mutex = try #require(sema.symbols.lookup(fqName: owner))
            #expect(sema.symbols.symbol(mutex)?.kind == .interface)
            let sourceFileID = sema.symbols.sourceFileID(for: mutex)
            #expect((sourceFileID.flatMap { manager.origin(of: $0) } == .bundledStdlib) == (resource != nil))

            let contracts = [
                ("lock", 0, true, "kk_mutex_lock", 2),
                ("lock", 1, true, "__kk_mutex_lock_owner", 3),
                ("unlock", 0, false, "kk_mutex_unlock", 1),
                ("unlock", 1, false, "__kk_mutex_unlock_owner", 2),
            ]
            for (member, arity, suspend, externalName, loweredArity) in contracts {
                let name = ctx.interner.intern(member)
                #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: arity) == (resource != nil))
                let matches = sema.symbols.lookupAll(fqName: owner + [name]).filter {
                    sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity
                }
                try #require(matches.count == 1)
                let method = try #require(matches.first)
                let signature = try #require(sema.symbols.functionSignature(for: method))
                #expect(signature.receiverType != nil)
                #expect(signature.parameterTypes == (arity == 0 ? [] : [sema.types.nullableAnyType]))
                #expect(signature.valueParameterHasDefaultValues == (arity == 0 ? [] : [false]))
                let labels = signature.valueParameterSymbols.compactMap {
                    sema.symbols.symbol($0)?.name
                }.map(ctx.interner.resolve)
                #expect(labels == (arity == 0 ? [] : ["owner"]))
                #expect(signature.returnType == sema.types.unitType)
                #expect(signature.isSuspend == suspend)
                if resource != nil && arity == 1 {
                    let slot = member == "lock"
                        ? RuntimeSynchronizationInterfaceSlots.Mutex.lockOwner
                        : RuntimeSynchronizationInterfaceSlots.Mutex.unlockOwner
                    #expect(sema.symbols.nominalLayout(for: mutex)?.vtableSlots[method] == slot)
                }
                let declaredIn = sema.symbols.sourceFileID(for: method)
                #expect((declaredIn.flatMap { manager.origin(of: $0) } == .bundledStdlib) == (resource != nil))

                var calls = 0
                for declaration in kir.arena.declarations {
                    guard case let .function(record) = declaration else { continue }
                    for instruction in record.body {
                        guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction,
                              ctx.interner.resolve(callee) == externalName
                        else { continue }
                        #expect(symbol == method)
                        #expect(arguments.count == loweredArity)
                        #expect(canThrow)
                        calls += 1
                    }
                }
                #expect(calls == 1)
            }
        }
    }
}

@Suite
struct SemaphoreSourceOwnershipTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceSemaphoreRetainsTheSuspendAndThrowContracts(profile: StdlibProfile) throws {
        let user = "semaphore-user.kt"
        let source = """
        import kotlinx.coroutines.sync.Semaphore
        suspend fun handoff(semaphore: Semaphore) {
            semaphore.acquire()
            semaphore.release()
        }
        """
        let path = "__bundled_native/Semaphore.kt"
        let declaration = try BundledStdlib.collectBundledStdlibSources(profile: profile).first {
            $0.path == path
        }
        #expect((declaration != nil) == (profile == .full))
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path == path
        })
        let routes: [(target: TargetTriple, bundled: Bool)] = [
            (.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, true),
        ]
        for route in routes {
            let manager = SourceManager()
            _ = manager.addFile(path: user, contents: Data(source.utf8))
            let resource = route.bundled && !route.target.isWasm ? declaration : nil
            if let resource {
                _ = manager.addFile(path: resource.path, contents: resource.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "SemaphoreSourceOwnership", inputs: [user], outputPath: "unused.kir",
                    emit: .kirDump, target: route.target, includeStdlib: false,
                    allowDefaultStdlibLibrary: false, stdlibProfile: profile
                ),
                sourceManager: manager,
                diagnostics: DiagnosticEngine(),
                interner: StringInterner()
            )
            if profile == .minimal {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains {
                    $0.code == "KSWIFTK-LIB-0036" && $0.message.contains("kotlinx.coroutines.sync.Semaphore")
                })
                continue
            }
            if resource == nil && !route.target.isWasm {
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError)
                let sema = try #require(ctx.sema)
                let owner = ["kotlinx", "coroutines", "sync", "Semaphore"].map(ctx.interner.intern)
                #expect(sema.symbols.lookupNominal(fqName: owner) == nil)
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let owner = ["kotlinx", "coroutines", "sync", "Semaphore"].map(ctx.interner.intern)
            let semaphore = try #require(sema.symbols.lookup(fqName: owner))
            #expect(sema.symbols.symbol(semaphore)?.kind == .interface)
            let sourceFileID = sema.symbols.sourceFileID(for: semaphore)
            #expect((sourceFileID.flatMap { manager.origin(of: $0) } == .bundledStdlib) == (resource != nil))

            for (member, suspend, expectedArity) in [("acquire", true, 2), ("release", false, 1)] {
                let name = ctx.interner.intern(member)
                #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 0) == (resource != nil))
                let matches = sema.symbols.lookupAll(fqName: owner + [name])
                try #require(matches.count == 1)
                let method = try #require(matches.first)
                let signature = try #require(sema.symbols.functionSignature(for: method))
                #expect(signature.receiverType != nil)
                #expect(signature.parameterTypes.isEmpty)
                #expect(signature.returnType == sema.types.unitType)
                #expect(signature.isSuspend == suspend)
                if resource != nil {
                    let layout = try #require(sema.symbols.nominalLayout(for: semaphore))
                    let slot = suspend
                        ? RuntimeSynchronizationInterfaceSlots.Semaphore.acquire
                        : RuntimeSynchronizationInterfaceSlots.Semaphore.release
                    #expect(layout.vtableSlots[method] == slot)
                }
                let declaredIn = sema.symbols.sourceFileID(for: method)
                #expect((declaredIn.flatMap { manager.origin(of: $0) } == .bundledStdlib) == (resource != nil))

                var calls = 0
                for declaration in kir.arena.declarations {
                    guard case let .function(record) = declaration else { continue }
                    for instruction in record.body {
                        guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction,
                              ctx.interner.resolve(callee) == "kk_semaphore_\(member)"
                        else { continue }
                        #expect(symbol == method)
                        #expect(arguments.count == expectedArity)
                        #expect(canThrow)
                        calls += 1
                    }
                }
                #expect(calls == 1)
            }
        }
    }
}

@Suite
struct SemaphoreOrdinaryMemberOwnershipTests {
    @Test func nativeInterfaceOwnsOrdinaryMembersAndPreservesExistingSlots() throws {
        let context = try kirContext(
            from: """
            import kotlinx.coroutines.sync.Semaphore

            class OwnSemaphore : Semaphore {
                override suspend fun acquire() {}
                override fun release() {}
                override fun tryAcquire(): Boolean = true
                override val availablePermits: Int get() = 3
            }
            fun read(value: Semaphore): Int = value.availablePermits
            fun take(value: Semaphore): Boolean = value.tryAcquire()
            fun own(value: OwnSemaphore): Int = value.availablePermits
            """,
            bundledStdlibFiles: ["native/Semaphore.kt", "kotlin/internal/Annotations.kt"]
        )
        let sema = try #require(context.sema)
        let kir = try #require(context.kir)
        let owner = ["kotlinx", "coroutines", "sync", "Semaphore"].map(context.interner.intern)
        let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
        let layout = try #require(sema.symbols.nominalLayout(for: nominal))
        let contract = RuntimeSynchronizationInterfaceSlots.Semaphore.self
        let expectedMethods = [("acquire", contract.acquire), ("release", contract.release), ("tryAcquire", contract.tryAcquire)]
        for (name, slot) in expectedMethods {
            let rows = sema.symbols.lookupAll(fqName: owner + [context.interner.intern(name)])
            try #require(rows.count == 1)
            #expect(layout.vtableSlots[rows[0]] == slot)
        }
        let method = try #require(sema.symbols.lookup(fqName: owner + [context.interner.intern("tryAcquire")]))
        let property = try #require(sema.symbols.lookup(fqName: owner + [context.interner.intern("availablePermits")]))
        #expect(layout.vtableSize == 3)
        #expect(kirInterfacePropertyGetterSlot(
            interfaceProperty: property, interfaceSymbol: nominal, sema: sema, interner: context.interner
        ) == contract.availablePermits)
        for member in [method, property] {
            #expect(sema.symbols.parentSymbol(for: member) == nominal)
            #expect(sema.symbols.externalLinkName(for: member) == nil)
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            let site = try #require(sema.symbols.symbol(member)?.declSite)
            #expect(context.sourceManager.path(of: site.start.file) == "__bundled_native/Semaphore.kt")
        }
        let expectedDispatches = [("read", contract.availablePermits), ("take", contract.tryAcquire)]
        let typeID = RuntimeTypeCheckToken.stableNominalTypeID(symbol: nominal, sema: sema, interner: context.interner)
        for (name, slot) in expectedDispatches {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: context.interner)
            #expect(body.contains { instruction in
                guard case let .virtualCall(_, _, _, _, _, _, _, dispatch) = instruction else { return false }
                return dispatch == .itableDynamic(interfaceTypeID: typeID, methodSlot: slot)
            })
        }
        let package = owner.dropLast()
        for name in ["availablePermits", "tryAcquire"] {
            #expect(sema.symbols.lookupAll(fqName: Array(package) + [context.interner.intern(name)]).isEmpty)
        }
    }

    @Test func wasmRetainsExistingExtensionCompatibilityRatherThanInventingMembers() throws {
        let path = "wasm/kotlinx/coroutines/sync/SemaphoreSync.kt"
        let source = """
        import kotlinx.coroutines.sync.Semaphore
        import kotlinx.coroutines.sync.availablePermits
        import kotlinx.coroutines.sync.tryAcquire
        fun read(value: Semaphore): Int = value.availablePermits
        fun take(value: Semaphore): Boolean = value.tryAcquire()
        """
        let nativeCatalog = try BundledStdlib.collectBundledStdlibSources()
        #expect(!nativeCatalog.contains { $0.path == "__bundled_\(path)" })
        let wasmCatalog = try BundledStdlib.collectBundledStdlibSources(forWasmTarget: true)
        #expect(!wasmCatalog.contains { $0.path == "__bundled_native/Semaphore.kt" })
        let user = "wasm-semaphore.kt"
        let context = try makeCompilationContext(
            inputs: [user], bundledStdlibFiles: [path, "kotlin/internal/Annotations.kt"], target: .wasmWASI
        )
        _ = context.sourceManager.addFile(path: user, contents: Data(source.utf8))
        try runToKIR(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let package = ["kotlinx", "coroutines", "sync"].map(context.interner.intern)
        let links = [("__kkSemaphoreAvailablePermits", "__kk_semaphore_availablePermits"),
                     ("__kkSemaphoreTryAcquire", "__kk_semaphore_tryAcquire")]
        for (name, link) in links {
            let symbol = try #require(sema.symbols.lookup(fqName: package + [context.interner.intern(name)]))
            #expect(sema.symbols.externalLinkName(for: symbol) == link)
        }
        let property = try #require(sema.symbols.lookup(fqName: package + [context.interner.intern("availablePermits")]))
        #expect(sema.symbols.extensionPropertyReceiverType(for: property) != nil)
        let method = try #require(sema.symbols.lookup(fqName: package + [context.interner.intern("tryAcquire")]))
        #expect(sema.symbols.functionSignature(for: method)?.receiverType != nil)
        let owner = package + [context.interner.intern("Semaphore")]
        for name in ["availablePermits", "tryAcquire"] {
            #expect(sema.symbols.lookupAll(fqName: owner + [context.interner.intern(name)]).isEmpty)
        }
    }
}
