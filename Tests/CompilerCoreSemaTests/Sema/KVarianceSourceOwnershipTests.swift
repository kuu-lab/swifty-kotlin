@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KVarianceSourceOwnershipTests {
    @Test func noStdlibDoesNotInventReflectionVarianceEnum() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in ["KVariance", "KTypeProjection"] {
            let fqName = ["kotlin", "reflect", name].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
    }

    @Test func declaredVarianceOwnsAllEnumEntries() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KVariance

        fun invariant(): KVariance = KVariance.INVARIANT
        fun input(): KVariance = KVariance.IN
        fun output(): KVariance = KVariance.OUT
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/reflect/KVariance.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KVariance"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let symbol = try #require(declarations.first)
        #expect(sema.symbols.symbol(symbol)?.kind == .enumClass)
        #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
        let file = try #require(sema.symbols.sourceFileID(for: symbol))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        for name in ["INVARIANT", "IN", "OUT"] {
            let entry = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(name)]))
            #expect(!sema.symbols.isSyntheticStubSymbol(entry))
        }
    }
    @Test func projectionConstructorAndPropertiesAreDeclared() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KType
        import kotlin.reflect.KTypeProjection
        import kotlin.reflect.KVariance

        fun create(type: KType): KTypeProjection = KTypeProjection(variance = KVariance.OUT, type = type)
        fun readVariance(projection: KTypeProjection): KVariance? = projection.variance
        fun readType(projection: KTypeProjection): KType? = projection.type
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["reflect/KType.kt", "reflect/KAnnotatedElement.kt", "reflect/KVariance.kt",
                     "reflect/KTypeProjection.kt", "internal/Annotations.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "KTypeProjection"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let projection = try #require(declarations.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(projection))
        let file = try #require(sema.symbols.sourceFileID(for: projection))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let constructor = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern("<init>")]))
        #expect(sema.symbols.externalLinkName(for: constructor) == "__kk_ktypeprojection_create_checked")
    }

}
