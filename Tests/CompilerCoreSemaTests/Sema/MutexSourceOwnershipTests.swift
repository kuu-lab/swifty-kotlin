@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MutexSourceOwnershipTests {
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
