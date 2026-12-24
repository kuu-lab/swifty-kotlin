@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
