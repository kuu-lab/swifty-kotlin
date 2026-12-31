@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeUnhandledExceptionHookSourceOwnershipTests {
    private let links = [
        "getUnhandledExceptionHook": "kk_native_getUnhandledExceptionHook",
        "setUnhandledExceptionHook": "kk_native_setUnhandledExceptionHook",
        "processUnhandledException": "kk_native_processUnhandledException",
        "terminateWithUnhandledException": "kk_native_terminateWithUnhandledException",
    ]

    @Test func noStdlibDoesNotInventHookAPI() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in Array(links.keys) + ["ReportUnhandledExceptionHook"] {
            let fqName = ["kotlin", "native", name].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
    }

    @Test func sourceHooksPreserveAbiAndThrowingContract() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        import kotlin.native.ReportUnhandledExceptionHook
        import kotlin.native.getUnhandledExceptionHook
        import kotlin.native.setUnhandledExceptionHook
        import kotlin.native.processUnhandledException
        import kotlin.native.terminateWithUnhandledException

        fun read(): ReportUnhandledExceptionHook? = getUnhandledExceptionHook()
        fun install(hook: ReportUnhandledExceptionHook?): ReportUnhandledExceptionHook? =
            setUnhandledExceptionHook(hook = hook)
        fun process(error: Throwable) { processUnhandledException(throwable = error) }
        fun terminate(error: Throwable): Nothing = terminateWithUnhandledException(throwable = error)
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["experimental/ExperimentalNativeApi.kt", "internal/Annotations.kt",
                     "IgnorableReturnValue.kt", "native/Runtime.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let native = ["kotlin", "native"].map(ctx.interner.intern)
        let alias = try #require(sema.symbols.lookup(fqName: native + [ctx.interner.intern("ReportUnhandledExceptionHook")]))
        #expect(sema.symbols.symbol(alias)?.kind == .typeAlias)
        #expect(sema.symbols.symbol(alias)?.flags.contains(.synthetic) == false)
        for (name, link) in links {
            let candidates = sema.symbols.lookupAll(fqName: native + [ctx.interner.intern(name)])
            #expect(candidates.count == 1)
            let symbol = try #require(candidates.first)
            let declaration = try #require(sema.symbols.symbol(symbol))
            #expect(!declaration.flags.contains(.synthetic))
            #expect(sema.symbols.externalLinkName(for: symbol) == link)
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            if name == "processUnhandledException" {
                #expect(signature.canThrow)
                #expect(declaration.flags.contains(.throwingFunction))
            }
        }
    }
}

@Suite
struct InvalidMutabilityExceptionSourceOwnershipTests {
    @Test func noStdlibDoesNotInventInvalidMutabilityException() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "InvalidMutabilityException"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceExceptionRetainsRuntimeSuperclassAndConstructorABI() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        import kotlin.native.concurrent.InvalidMutabilityException

        fun construct(message: String): RuntimeException = InvalidMutabilityException(message = message)
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["experimental/ExperimentalNativeApi.kt", "internal/Annotations.kt",
                     "native/concurrent/InvalidMutabilityException.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "InvalidMutabilityException"].map(ctx.interner.intern)
        let exceptions = sema.symbols.lookupAll(fqName: fqName)
        #expect(exceptions.count == 1)
        let exception = try #require(exceptions.first)
        let declaration = try #require(sema.symbols.symbol(exception))
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: exception))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let runtimeException = try #require(sema.symbols.lookup(fqName: ["kotlin", "RuntimeException"].map(ctx.interner.intern)))
        #expect(sema.types.isNominalSubtypeSymbol(exception, of: runtimeException))
        let constructors = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
        #expect(constructors.count == 1)
        let initializer = try #require(constructors.first)
        #expect(sema.symbols.externalLinkName(for: initializer) == "__kk_invalid_mutability_exception_new_message")
        let signature = try #require(sema.symbols.functionSignature(for: initializer))
        #expect(signature.parameterTypes == [sema.types.stringType])
    }
}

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
