@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct DslMarkerImportedOwnershipTests {
    private func checkMarkerMetadata(_ annotations: [MetadataAnnotationRecord]) {
        #expect(annotations.filter {
            $0.annotationFQName == KnownCompilerAnnotation.target.qualifiedName
                && $0.arguments == ["AnnotationTarget.ANNOTATION_CLASS"]
        }.count == 1)
        #expect(annotations.filter {
            $0.annotationFQName == KnownCompilerAnnotation.retention.qualifiedName
                && $0.arguments == ["AnnotationRetention.BINARY"]
        }.count == 1)
        #expect(annotations.filter {
            $0.annotationFQName == "kotlin.annotation.MustBeDocumented"
        }.count == 1)
        #expect(annotations.filter {
            $0.annotationFQName == KnownCompilerAnnotation.sinceKotlin.qualifiedName
                && $0.arguments.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == "1.1"
        }.count == 1)
    }

    @Test
    func realSourceArtifactKeepsCanonicalMarkerAndAliasWithoutFallbackShadow() throws {
        let root = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let library = root.appendingPathComponent("Marker.kklib")
        let files = ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt", "kotlin/DslMarker.kt"]
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let producer = makeCompilationContext(inputs: [], moduleName: "Marker", emit: .library,
            outputPath: library.path, includeStdlib: false, stdlibOnly: true, allowDefaultStdlibLibrary: false)
        for file in files {
            let source = try #require(sources.first { $0.path == "__bundled_\(file)" })
            _ = producer.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let producerSema = try #require(producer.sema)
        let producerMarkers = producerSema.symbols.lookupAll(fqName: ["kotlin", "DslMarker"].map(producer.interner.intern))
        try #require(producerMarkers.count == 1)
        let producerMarker = try #require(producerMarkers.first)
        #expect(producerSema.symbols.symbol(producerMarker)?.flags.contains(.synthetic) == false)
        checkMarkerMetadata(producerSema.symbols.annotations(for: producerMarker))
        try CodegenPhase().run(producer)
        let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: library.appendingPathComponent("manifest.json"))) as? [String: Any])
        #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
        let metadata = try #require(manifest["metadata"] as? String)
        let records = MetadataDecoder().decode(try Data(contentsOf: library.appendingPathComponent(metadata)))
        let markerRecords = records.filter { $0.fqName == "kotlin.DslMarker" && $0.kind == .annotationClass }
        try #require(markerRecords.count == 1)
        checkMarkerMetadata(try #require(markerRecords.first).annotations)

        let path = "/virtual/imported-dsl-marker.kt"
        let usage = """
            import kotlin.DslMarker as RealMarker
            @RealMarker annotation class Marker
            @Marker class Outer { fun route(): Int = 2 }
            @Marker class Inner
            fun route(): Int = 4
            fun Outer.probe(): Inner.() -> Int = { route() }
            """
        for imported in [false, true] {
            let ctx = if imported {
                makeCompilationContext(inputs: [path], includeStdlib: false,
                    stdlibLibraryPath: library.path, allowDefaultStdlibLibrary: false)
            } else {
                try CompilerTestSupport.makeCompilationContext(inputs: [path], bundledStdlibFiles: files)
            }
            _ = ctx.sourceManager.addFile(path: path, contents: Data(usage.utf8))
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let annotation = try #require(sema.types.annotationInterfaceSymbol)
            #expect(ctx.symbol("kotlin.Annotation") == annotation)
            #expect(sema.symbols.isImportedStdlibSymbol(annotation) == imported)
            #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0102").isEmpty)
            let markerIDs = sema.symbols.lookupAll(fqName: ["kotlin", "DslMarker"].map(ctx.interner.intern))
            let markerTrace = markerIDs.compactMap { id in sema.symbols.symbol(id).map {
                "id=\(id) kind=\($0.kind) flags=\($0.flags) imported=\(sema.symbols.isImportedStdlibSymbol(id))"
            }}
            // Lazy imports may create a package shell for the constructor prefix.
            // It is not a second annotation declaration or a fallback nominal.
            let declarations = markerIDs.filter { sema.symbols.symbol($0)?.kind != .package }
            try #require(declarations.count == 1, "imported=\(imported), \(markerTrace)")
            let marker = try #require(declarations.first)
            #expect(sema.symbols.symbol(marker)?.kind == .annotationClass)
            #expect(sema.symbols.isImportedStdlibSymbol(marker) == imported)
            #expect(sema.symbols.symbol(marker)?.flags.contains(.importedLibrary) == imported)
            if !imported {
                #expect(sema.symbols.symbol(marker)?.flags.contains(.synthetic) == false)
                let file = try #require(sema.symbols.sourceFileID(for: marker))
                #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            }
            checkMarkerMetadata(sema.symbols.annotations(for: marker))
            let userMarker = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("Marker")]))
            #expect(sema.symbols.annotations(for: userMarker).contains { $0.annotationFQName == KnownCompilerAnnotation.dslMarker.qualifiedName })
            #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.map(\.code) == ["KSWIFTK-SEMA-DSLMARKER"])
            #expect(!sema.bindings.callBindings.values.contains { binding in
                sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) == "route" } ?? false
            })
        }
    }
}
