@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AwaitCancellationSourceTests {
    @Test(arguments: StdlibProfile.allCases)
    func sourceAndBootstrapPreserveSuspensionAndCancellationChannels(profile: StdlibProfile) throws {
        let source = """
        import kotlinx.coroutines.awaitCancellation
        suspend fun stopUntilCancelled(): Nothing = awaitCancellation()
        """
        let native = try BundledStdlib.collectBundledStdlibSources(profile: profile)
        let path = "__bundled_native/AwaitCancellation.kt"
        let declaration = native.first { $0.path == path }
        #expect((declaration != nil) == (profile == .full))
        #expect(try !BundledStdlib.collectBundledStdlibSources(profile: profile, forWasmTarget: true).contains {
            $0.path.hasSuffix("/AwaitCancellation.kt")
        })
        let routes: [(target: TargetTriple, bundled: Bool)] = [
            (.hostDefault(), false), (.hostDefault(), true), (.wasmWASI, true),
        ]
        for route in routes {
            let user = "await-cancellation-user.kt"
            let manager = SourceManager()
            _ = manager.addFile(path: user, contents: Data(source.utf8))
            let resource = route.bundled && !route.target.isWasm ? declaration : nil
            if let resource {
                _ = manager.addFile(path: resource.path, contents: resource.contents, origin: .bundledStdlib)
            }
            let ctx = CompilationContext(
                options: CompilerOptions(
                    moduleName: "AwaitCancellationSource", inputs: [user], outputPath: "unused.kir",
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
                    $0.code == "KSWIFTK-LIB-0036" && $0.message.contains("kotlinx.coroutines.awaitCancellation")
                })
                continue
            }
            try runToLowering(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let kir = try #require(ctx.kir)
            let owner = ["kotlinx", "coroutines"].map(ctx.interner.intern)
            let name = ctx.interner.intern("awaitCancellation")
            #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 0) == (resource != nil))
            let matches = sema.symbols.lookupAll(fqName: owner + [name])
            try #require(matches.count == 1)
            let function = try #require(matches.first)
            let declaredAt = sema.symbols.symbol(function)?.declSite
            #expect((declaredAt.flatMap { manager.origin(of: $0.start.file) } == .bundledStdlib) == (resource != nil))
            let signature = try #require(sema.symbols.functionSignature(for: function))
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == sema.types.nothingType)
            #expect(signature.isSuspend)

            var parkedCalls = 0
            var throwingWrappers = 0
            for declaration in kir.arena.declarations {
                guard case let .function(record) = declaration else { continue }
                for instruction in record.body {
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction else { continue }
                    switch ctx.interner.resolve(callee) {
                    case "kk_await_cancellation":
                        #expect(symbol == function)
                        #expect(arguments.count == 1, "Only the hidden continuation crosses this entry")
                        #expect(!canThrow, "Cancellation is transported by resumption, not an outThrown slot")
                        parkedCalls += 1
                    case "kk_coroutine_call_suspend_wrapper":
                        #expect(canThrow, "The suspension wrapper must still propagate resumption failure")
                        throwingWrappers += 1
                    default:
                        break
                    }
                }
            }
            #expect(parkedCalls == 1)
            #expect(throwingWrappers == 1)
        }
    }
}
