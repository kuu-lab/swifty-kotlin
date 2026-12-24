@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct WasExperimentalSourceOwnershipTests {
    @Test func sourceOwnedInternalMarkerOnActualBundledConsumer() throws {
        let ctx = makeContextFromSource("fun main(): Int = 1")
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["WasExperimental.kt", "ExperimentalStdlibApi.kt", "SinceKotlin.kt", "concurrent/Volatile/Stdlib.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "WasExperimental"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        let declaration = try #require(sema.symbols.symbol(marker))
        #expect(declaration.kind == .annotationClass)
        #expect(declaration.visibility == .internal)
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let constructors = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
            .compactMap { sema.symbols.functionSignature(for: $0) }
        let constructor = try #require(constructors.first { $0.parameterTypes.count == 1 })
        #expect(constructor.valueParameterIsVararg == [true])
        let argument = try #require(constructor.valueParameterSymbols.first)
        #expect(sema.symbols.symbol(argument)?.name == ctx.interner.intern("markerClass"))
        let volatile = try #require(sema.symbols.lookup(fqName: ["kotlin", "concurrent", "Volatile"].map(ctx.interner.intern)))
        #expect(sema.symbols.annotations(for: volatile).contains {
            KnownCompilerAnnotation.wasExperimental.matches($0.annotationFQName) &&
                $0.arguments == ["ExperimentalStdlibApi::class"]
        })
    }

    @Test func bareMetadataBootstrapRemains() throws {
        let ctx = makeContextFromSource("""
        annotation class Marker
        @WasExperimental(markerClass = Marker::class)
        fun stable(): Int = 1
        """)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let marker = try #require(sema.symbols.lookup(fqName: ["kotlin", "WasExperimental"].map(ctx.interner.intern)))
        let declaration = try #require(sema.symbols.symbol(marker))
        #expect(declaration.kind == .annotationClass)
        #expect(declaration.flags.contains(.synthetic))
        let function = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("stable")]))
        #expect(sema.symbols.annotations(for: function).contains {
            KnownCompilerAnnotation.wasExperimental.matches($0.annotationFQName) &&
                $0.arguments == ["markerClass=Marker::class"]
        })
    }
}
