@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StdlibMarkerSourceOwnershipTests {
    enum Marker: CaseIterable, Sendable {
        case obsoleteWorkers
        case experimentalTime

        var packagePath: String {
            switch self {
            case .obsoleteWorkers: "native.concurrent"
            case .experimentalTime: "time"
            }
        }
        var name: String {
            switch self {
            case .obsoleteWorkers: "ObsoleteWorkersApi"
            case .experimentalTime: "ExperimentalTime"
            }
        }
        var path: String { "kotlin/\(packagePath.replacingOccurrences(of: ".", with: "/"))/\(name).kt" }
        var expectedLevel: String {
            switch self {
            case .obsoleteWorkers: "WARNING"
            case .experimentalTime: "ERROR"
            }
        }
    }

    @Test(arguments: Marker.allCases, [false, true])
    func markerAvailabilityAndMetadataMatchDeclarations(marker: Marker, bundled: Bool) throws {
        let markerName = "kotlin.\(marker.packagePath).\(marker.name)"
        let source = """
        import \(markerName)
        @\(marker.name)
        fun api() {}
        @OptIn(\(marker.name)::class)
        fun caller() { api() }
        """
        let ctx = try withTemporaryFile(contents: source) { path in
            let context = bundled
                ? try makeCompilationContext(inputs: [path], bundledStdlibFiles: ["kotlin/RequiresOptIn.kt", marker.path])
                : makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runSema(context)
            return context
        }
        let sema = try #require(ctx.sema)
        let fqName = markerName.split(separator: ".").map { ctx.interner.intern(String($0)) }
        if marker == .experimentalTime && !bundled {
            #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
            #expect(sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")]).isEmpty)
            return
        }
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let symbol = try #require(markers.first)
        #expect(sema.symbols.symbol(symbol)?.kind == .annotationClass)
        #expect(sema.symbols.isSyntheticStubSymbol(symbol) == !bundled)
        let optIn = sema.symbols.annotations(for: symbol).filter { $0.annotationFQName == "kotlin.RequiresOptIn" }
        #expect(optIn.count == 1)
        let record = try #require(optIn.first)
        #expect(record.arguments.contains { $0.replacingOccurrences(of: " ", with: "").contains("RequiresOptIn.Level.\(marker.expectedLevel)") })
        let constructors = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")])
        #expect(constructors.count == 1)
        if bundled {
            let initID = try #require(constructors.first)
            #expect(!sema.symbols.isSyntheticStubSymbol(initID))
        }
    }
}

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

@Suite
struct ExpectRefinementSourceOwnershipTests {
    @Test func noStdlibDoesNotInventExpectRefinement() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "experimental", "ExpectRefinement"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func declaredMarkerPreservesExpectOnlyValidation() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(ExperimentalMultiplatform::class)
        import kotlin.experimental.ExpectRefinement

        @ExpectRefinement
        class Ordinary
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["annotations/Multiplatform.kt", "experimental/ExpectRefinement.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "experimental", "ExpectRefinement"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        let decl = try #require(sema.symbols.symbol(marker))
        #expect(decl.kind == .annotationClass)
        #expect(!decl.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-EXPECT-REFINEMENT" }
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct BetaInteropApiSourceOwnershipTests {
    @Test func noStdlibDoesNotInventBetaMarker() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "BetaInteropApi"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func explicitSourceMarkerCarriesWarningOptIn() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.cinterop.BetaInteropApi
        @BetaInteropApi
        fun api() {}
        fun caller() { api() }
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlinx/cinterop/BetaInteropApi.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "BetaInteropApi"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(marker))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let warnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
        }
        #expect(warnings.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.hasError)
    }
}
