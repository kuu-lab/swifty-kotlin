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
