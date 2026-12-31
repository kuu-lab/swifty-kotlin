@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CleanerSourceOwnershipTests {
    @Test func noStdlibDoesNotInventCleanerFactory() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "ref", "createCleaner"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceFactoryPreservesGenericCallbackAndPrivateBridge() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        import kotlin.native.ref.Cleaner
        import kotlin.native.ref.createCleaner

        fun makeCleaner(resource: String?): Cleaner =
            createCleaner(resource = resource, cleanupAction = { _: String? -> })
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["experimental/ExperimentalNativeApi.kt", "internal/Annotations.kt", "native/ref/Cleaner.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let packageName = ["kotlin", "native", "ref"].map(ctx.interner.intern)
        let factories = sema.symbols.lookupAll(fqName: packageName + [ctx.interner.intern("createCleaner")])
        let factory = try #require(factories.first)
        #expect(factories.count == 1)
        let declaration = try #require(sema.symbols.symbol(factory))
        #expect(!declaration.flags.contains(.synthetic))
        #expect(declaration.visibility == .public)
        let signature = try #require(sema.symbols.functionSignature(for: factory))
        #expect(signature.typeParameterSymbols.count == 1)
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == ["resource", "cleanupAction"])
        #expect(sema.symbols.externalLinkName(for: factory) == nil)
        let bridge = try #require(sema.symbols.lookup(fqName: packageName + [ctx.interner.intern("createCleanerBridge")]))
        #expect(sema.symbols.symbol(bridge)?.visibility == .private)
        #expect(sema.symbols.externalLinkName(for: bridge) == "kk_cleaner_create")
    }
}

@Suite
struct NativeWeakReferenceSourceOwnershipTests {
    @Test
    func aDeclarationWithoutAnOptInRequirementKeepsItsOwnAnnotations() throws {
        let ctx = try semaContext(from: """
        package kotlin.experimental
        annotation class ExperimentalNativeApi
        """)
        let sema = try #require(ctx.sema)
        let marker = try #require(ctx.symbol("kotlin.experimental.ExperimentalNativeApi"))
        #expect(!sema.symbols.annotations(for: marker).contains { $0.annotationFQName == "kotlin.RequiresOptIn" })
    }

    @Test func noStdlibDoesNotInventNativeWeakReference() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "ref", "WeakReference"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        #expect(ctx.symbol("kotlin.native.ref") == nil)
    }

    @Test func sourceNominalAndMembersPreserveGenericReferentAndPrivateBridges() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        import kotlin.native.ref.WeakReference
        import kotlin.native.ref.value
        import kotlin.native.ref.clear

        fun construct(value: String): WeakReference<String> = WeakReference(referred = value)
        fun read(reference: WeakReference<String>): String? = reference.value
        fun get(reference: WeakReference<String>): String? = reference.get()
        fun clear(reference: WeakReference<*>) { reference.clear() }
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["experimental/ExperimentalNativeApi.kt", "internal/Annotations.kt",
                     "native/ref/Weak.kt", "native/ref/WeakPrivate.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = ["kotlin", "native", "ref"].map(ctx.interner.intern)
        let fqName = owner + [ctx.interner.intern("WeakReference")]
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let reference = try #require(declarations.first)
        let marker = try #require(ctx.symbol("kotlin.experimental.ExperimentalNativeApi"))
        #expect(!sema.symbols.isSyntheticStubSymbol(marker))
        #expect(sema.symbols.annotations(for: marker).filter { $0.annotationFQName == "kotlin.RequiresOptIn" }.count == 1)
        #expect(!sema.symbols.isSyntheticStubSymbol(reference))
        let file = try #require(sema.symbols.sourceFileID(for: reference))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let constructor = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern("<init>")]))
        #expect(sema.symbols.externalLinkName(for: constructor) == "kk_weak_ref_create")
        for name in ["get", "clear"] {
            let member = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(name)]))
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            #expect(sema.symbols.externalLinkName(for: member) == nil)
        }
        for (name, link) in [("__weakReferenceGet", "kk_weak_ref_get"), ("__weakReferenceClear", "kk_weak_ref_clear")] {
            let bridge = try #require(sema.symbols.lookup(fqName: owner + [ctx.interner.intern(name)]))
            #expect(sema.symbols.symbol(bridge)?.visibility == .private)
            #expect(sema.symbols.externalLinkName(for: bridge) == link)
        }
    }
}
