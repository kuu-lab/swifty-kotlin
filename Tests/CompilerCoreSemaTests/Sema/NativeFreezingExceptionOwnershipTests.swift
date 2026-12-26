@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NativeFreezingExceptionOwnershipTests {
    private func contextWithFreezingDeclaration(_ usage: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(usage)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["internal/Annotations.kt", "native/concurrent/Freezing.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        return ctx
    }

    @Test func noStdlibDoesNotInventDeprecatedNativeException() throws {
        let ctx = makeContextFromSource("""
            import kotlin.native.concurrent.FreezingException
            fun typed(value: FreezingException): FreezingException = value
            """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "FreezingException"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        // RuntimeException is a language/platform bootstrap, not a removed Native API.
        #expect(sema.symbols.lookup(fqName: ["kotlin", "RuntimeException"].map(ctx.interner.intern)) != nil)
    }

    @Test func declaredExceptionRetainsRuntimeSuperclassAndConstructorABI() throws {
        let ctx = try contextWithFreezingDeclaration("""
            @file:Suppress("DEPRECATION_ERROR")
            import kotlin.native.concurrent.FreezingException

            fun construct(toFreeze: Any, blocker: Any): RuntimeException =
                FreezingException(toFreeze = toFreeze, blocker = blocker)
            """)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "FreezingException"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let exception = try #require(declarations.first)
        let declaration = try #require(sema.symbols.symbol(exception))
        #expect(declaration.kind == .class)
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: exception))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let runtimeException = try #require(sema.symbols.lookup(fqName: ["kotlin", "RuntimeException"].map(ctx.interner.intern)))
        #expect(sema.types.isNominalSubtypeSymbol(exception, of: runtimeException))
        let constructors = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
        #expect(constructors.count == 1)
        let constructor = try #require(constructors.first)
        #expect(sema.symbols.externalLinkName(for: constructor) == "__kk_freezing_exception_new")
        let signature = try #require(sema.symbols.functionSignature(for: constructor))
        #expect(signature.parameterTypes == [sema.types.anyType, sema.types.anyType])
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == ["toFreeze", "blocker"])
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == constructor })
        #expect(sema.symbols.annotations(for: exception).contains {
            $0.annotationFQName == "kotlin.DeprecatedSinceKotlin"
                && $0.arguments.contains { $0.contains("2.1") }
        })
    }

    @Test func sourceDeclarationRetainsErrorLevelDeprecation() throws {
        let ctx = try contextWithFreezingDeclaration("""
            import kotlin.native.concurrent.FreezingException
            fun construct(): FreezingException = FreezingException("target", "blocker")
            """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-DEPRECATED" && $0.message.contains("FreezingException")
        })
    }
}
