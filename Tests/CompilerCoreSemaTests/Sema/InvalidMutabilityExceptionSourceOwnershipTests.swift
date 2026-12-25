@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
